# 4. Playbook de contención

Incidente FleetPay. Arranca a T+02:00, cuando la exfiltración puede seguir activa. El objetivo es contener en **30 minutos**.
Cada paso trae el comando, cómo comprobar que funcionó y cómo deshacerlo.

Los comandos son para **PowerShell con AWS CLI v2**. Los JSON van en archivos con `file://` porque PowerShell 5.1 le quita las
comillas dobles al JSON en línea cuando se lo pasa a un ejecutable, y el comando falla o hace otra cosa.

## Antes de empezar

Hacen falta dos personas: el responsable del incidente, que decide, y un operador, que ejecuta y anota cada comando con su hora
UTC en la bitácora. El operador trabaja con un rol de respuesta a incidentes, **nunca** con un usuario de la cuenta comprometida.

```powershell
$REGION    = "us-east-2"
$ACCOUNT   = "123456789012"
$INCIDENT  = "IR-2026-FLEETPAY"
$SVC       = "svc-monitoring"
$USER_INI  = "USUARIO_DEL_CONSOLELOGIN"   # userIdentity.userName del evento ConsoleLogin de T+00:00
$INSTANCE  = "i-0abc1234def56789"
$EVIDENCIA = "fleetpay-ir-evidence-$ACCOUNT"
$CARPETA   = "C:\IR\$INCIDENT"; New-Item -ItemType Directory -Force $CARPETA | Out-Null
```

Para saber quién es `$USER_INI`:

```powershell
aws cloudtrail lookup-events --region us-east-1 --lookup-attributes AttributeKey=EventName,AttributeValue=ConsoleLogin --max-results 50 --query "Events[].[EventTime,Username,CloudTrailEvent]" --output text | Select-String "185.220.101.22"
```

Los `ConsoleLogin` de usuarios IAM casi siempre quedan en `us-east-1`, aunque se trabaje en otra región.

### Paso 0. Registrar el estado actual (5 minutos)

Es la foto de cómo estaba todo antes de tocar nada. Sin ella no hay rollback.

```powershell
foreach ($u in $SVC, $USER_INI) {
  aws iam get-user --user-name $u                     | Out-File "$CARPETA\estado-$u-user.json"
  aws iam list-access-keys --user-name $u             | Out-File "$CARPETA\estado-$u-keys.json"
  aws iam list-attached-user-policies --user-name $u  | Out-File "$CARPETA\estado-$u-politicas.json"
  aws iam list-user-policies --user-name $u           | Out-File "$CARPETA\estado-$u-inline.json"
  aws iam list-mfa-devices --user-name $u             | Out-File "$CARPETA\estado-$u-mfa.json"
  aws iam list-groups-for-user --user-name $u         | Out-File "$CARPETA\estado-$u-grupos.json"
}
```
```powershell
aws ec2 describe-instances --instance-ids $INSTANCE --region $REGION | Out-File "$CARPETA\estado-instancia.json"
```

---

## Paso 1. Revocar credenciales

Las access keys de los dos usuarios se desactivan, **no se borran**. Al borrarlas se pierde el `AccessKeyId`, que es lo que une
la llave con su actividad en CloudTrail.

```powershell
foreach ($u in $SVC, $USER_INI) {
  $keys = aws iam list-access-keys --user-name $u --query "AccessKeyMetadata[].AccessKeyId" --output text
  foreach ($k in ($keys -split "\s+" | Where-Object { $_ })) {
    aws iam update-access-key --user-name $u --access-key-id $k --status Inactive
    "$(Get-Date -Format u) $u $k Inactive" | Add-Content "$CARPETA\bitacora.txt"
  }
}
```

**Verificar:** `aws iam list-access-keys --user-name $SVC --query "AccessKeyMetadata[].[AccessKeyId,Status]"` → todas `Inactive`.

**Rollback:** `aws iam update-access-key --user-name USUARIO --access-key-id AKIA... --status Active`. Solo para una llave
legítima y después de confirmar que el atacante no la usó. Lo mejor es crear una llave nueva y dejar la vieja inactiva.

## Paso 2. Desactivar los usuarios IAM

En IAM no hay un botón para desactivar un usuario. Lo que se hace es quitarle la contraseña de consola, adjuntarle una
denegación total y quitarle el permiso que consiguió el atacante.

```powershell
foreach ($u in $SVC, $USER_INI) {
  aws iam delete-login-profile --user-name $u
  aws iam attach-user-policy --user-name $u --policy-arn arn:aws:iam::aws:policy/AWSDenyAll
  aws iam tag-user --user-name $u --tags Key=incident,Value=$INCIDENT Key=estado,Value=contenido
}
```
```powershell
aws iam detach-user-policy --user-name $SVC --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
```

`AWSDenyAll` es una política administrada de AWS que niega todo. Un deny explícito le gana a cualquier `Allow`, incluso a
`AdministratorAccess`, y se evalúa en cada llamada, así que corta de inmediato lo que el usuario todavía pudiera hacer.

**Los usuarios no se borran.** Hacen falta para la investigación, y para borrarlos primero habría que quitarles llaves y políticas.

**Verificar:**

```powershell
aws iam list-attached-user-policies --user-name $SVC --query "AttachedPolicies[].PolicyName"
```

Debe mostrar `AWSDenyAll` y ya no `AdministratorAccess`. `aws iam get-login-profile --user-name $SVC` debe dar `NoSuchEntity`.

**Rollback:**

| Acción | Cómo revertirla |
|---|---|
| `AWSDenyAll` | `aws iam detach-user-policy --user-name USUARIO --policy-arn arn:aws:iam::aws:policy/AWSDenyAll` |
| `AdministratorAccess` quitada | `aws iam attach-user-policy ...`, pero **no se debe revertir** porque la puso el atacante |
| Contraseña de `svc-monitoring` | **No se revierte.** La creó el atacante, y una cuenta de servicio no debería tener contraseña |
| Contraseña de `$USER_INI` | La original no se puede recuperar. Se le crea una nueva con cambio obligatorio, y solo después de activar MFA: `aws iam create-login-profile --user-name USUARIO --password "TEMPORAL" --password-reset-required` |

## Paso 3. Revocar las sesiones activas

Desactivar las llaves no invalida las credenciales temporales de STS que ya se emitieron. El atacante puede tener:

- sesiones de los usuarios IAM, que ya quedan bloqueadas por `AWSDenyAll` porque se evalúa en cada llamada;
- credenciales del **rol de la instancia** `i-0abc1234def56789`, sacadas del servicio de metadatos (IMDS). Sirven fuera de la
  instancia aunque esta quede aislada, hasta que expiren;
- credenciales del **rol de la tarea ECS** maliciosa.

Para los roles se niega cualquier token emitido antes de este momento. Es lo mismo que hace el botón «Revoke active sessions» de
la consola de IAM.

```powershell
$ROL_INSTANCIA = (aws ec2 describe-instances --instance-ids $INSTANCE --region $REGION --query "Reservations[0].Instances[0].IamInstanceProfile.Arn" --output text) -replace ".*/", ""
$ROL = aws iam get-instance-profile --instance-profile-name $ROL_INSTANCIA --query "InstanceProfile.Roles[0].RoleName" --output text
$ahora = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
@"
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Deny",
    "Action": "*",
    "Resource": "*",
    "Condition": { "DateLessThan": { "aws:TokenIssueTime": "$ahora" } }
  }]
}
"@ | Set-Content -Encoding ascii "$CARPETA\revocar-sesiones.json"
aws iam put-role-policy --role-name $ROL --policy-name AWSRevokeOlderSessions --policy-document "file://$CARPETA\revocar-sesiones.json"
```

El `put-role-policy` se repite con el rol de la tarea ECS (el `taskRoleArn` de la task definition del paso 4b) y con cualquier
rol que haya asumido el atacante. Para encontrarlos, se buscan los `AssumeRole` en CloudTrail desde T+00:00.

**Verificar:** `aws iam get-role-policy --role-name $ROL --policy-name AWSRevokeOlderSessions`. Las cargas legítimas piden
credenciales nuevas, con fecha posterior, y siguen funcionando.

**Rollback:** `aws iam delete-role-policy --role-name $ROL --policy-name AWSRevokeOlderSessions`, pero solo cuando ya hayan
expirado todas las credenciales emitidas antes de la contención. Para un rol son 12 horas como máximo.

## Paso 4. Aislar la instancia en un grupo de seguridad de cuarentena

```powershell
$VPC = aws ec2 describe-instances --instance-ids $INSTANCE --region $REGION --query "Reservations[0].Instances[0].VpcId" --output text
$SG_ORIGINALES = aws ec2 describe-instances --instance-ids $INSTANCE --region $REGION --query "Reservations[0].Instances[0].SecurityGroups[].GroupId" --output text
$SG_ORIGINALES | Out-File "$CARPETA\sg-originales.txt"
$SG_Q = aws ec2 create-security-group --group-name "ir-cuarentena-$INCIDENT" --description "IR cuarentena sin trafico" --vpc-id $VPC --region $REGION --query GroupId --output text
aws ec2 revoke-security-group-egress --group-id $SG_Q --region $REGION --ip-permissions "IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]"
aws ec2 modify-instance-attribute --instance-id $INSTANCE --groups $SG_Q --region $REGION
aws ec2 modify-instance-attribute --instance-id $INSTANCE --disable-api-termination --region $REGION
aws ec2 create-tags --resources $INSTANCE --tags Key=incident,Value=$INCIDENT Key=estado,Value=cuarentena --region $REGION
```

Un grupo de seguridad nuevo viene con una regla de salida a todo internet, y el segundo comando la quita. Así el de cuarentena
queda sin reglas de entrada ni de salida.

Este paso tiene tres límites:

1. **Las conexiones ya abiertas pueden seguir.** Los grupos de seguridad tienen estado, y cambiar el grupo no siempre corta al
   instante una conexión que ya está rastreada. Para cortar la exfiltración hacia Tor se agrega un deny en la NACL de la subred,
   que no tiene estado y aplica de inmediato. La regla 1 se evalúa antes que todas las demás:

```powershell
$SUBNET = aws ec2 describe-instances --instance-ids $INSTANCE --region $REGION --query "Reservations[0].Instances[0].SubnetId" --output text
$NACL = aws ec2 describe-network-acls --region $REGION --filters "Name=association.subnet-id,Values=$SUBNET" --query "NetworkAcls[0].NetworkAclId" --output text
aws ec2 create-network-acl-entry --network-acl-id $NACL --region $REGION --rule-number 1 --egress --protocol -1 --rule-action deny --cidr-block 185.220.101.22/32
aws ec2 create-network-acl-entry --network-acl-id $NACL --region $REGION --rule-number 1 --ingress --protocol -1 --rule-action deny --cidr-block 185.220.101.22/32
```

2. **El canal DNS no pasa por el grupo de seguridad.** Las consultas al resolver de Amazon (`169.254.169.253` o la IP `.2` de la
   VPC) no las filtran ni los grupos de seguridad ni las NACL. Para cortar la exfiltración por DNS hay dos caminos: una regla de
   **Route 53 Resolver DNS Firewall** que bloquee los dominios del túnel, que vienen en el hallazgo de GuardDuty, o apagar la
   instancia después de capturar la memoria.
3. **Si la instancia está en un Auto Scaling group**, el grupo puede reemplazarla o terminarla, así que primero hay que sacarla:
   `aws autoscaling detach-instances --instance-ids $INSTANCE --auto-scaling-group-name NOMBRE_ASG --no-should-decrement-desired-capacity --region $REGION`.

**Captura de memoria.** Si hace falta, se hace con SSM (por ejemplo con AVML) **antes** de la cuarentena, o dejando en el grupo
de cuarentena una salida a 443 solo hacia los endpoints de VPC de SSM. Sin ninguna salida, el agente de SSM no responde.

**Verificar:**

```powershell
aws ec2 describe-instances --instance-ids $INSTANCE --region $REGION --query "Reservations[0].Instances[0].SecurityGroups"
```

Solo debe aparecer `ir-cuarentena-...`. En VPC Flow Logs ya no debe haber tráfico `ACCEPT` de `10.0.2.45` hacia `185.220.101.22`.

**Rollback:**

```powershell
aws ec2 modify-instance-attribute --instance-id $INSTANCE --groups ((Get-Content "$CARPETA\sg-originales.txt") -split "\s+" | Where-Object { $_ }) --region $REGION
```
```powershell
aws ec2 delete-network-acl-entry --network-acl-id $NACL --rule-number 1 --egress --region $REGION
```
```powershell
aws ec2 delete-network-acl-entry --network-acl-id $NACL --rule-number 1 --ingress --region $REGION
```

En la práctica, una instancia comprometida **no vuelve a producción**. Se reconstruye desde una imagen limpia. El rollback está
por si se aisló la instancia equivocada.

### Paso 4b. Detener la carga maliciosa de ECS

Este paso no estaba en la lista original, pero mientras la tarea con `attacker/exfil` siga corriendo puede seguir sacando datos.

```powershell
$TD = "FAMILIA:REVISION"   # de responseElements.taskDefinition.taskDefinitionArn del RegisterTaskDefinition de T+01:40
aws ecs describe-task-definition --task-definition $TD --region $REGION | Out-File "$CARPETA\taskdef-maliciosa.json"
$CLUSTER = "NOMBRE_CLUSTER"
$TAREAS = aws ecs list-tasks --cluster $CLUSTER --family ($TD -split ":")[0] --region $REGION --query "taskArns" --output text
aws ecs describe-tasks --cluster $CLUSTER --tasks ($TAREAS -split "\s+") --region $REGION | Out-File "$CARPETA\tareas-maliciosas.json"
foreach ($t in ($TAREAS -split "\s+" | Where-Object { $_ })) { aws ecs stop-task --cluster $CLUSTER --task $t --reason "$INCIDENT contencion" --region $REGION }
aws ecs deregister-task-definition --task-definition $TD --region $REGION | Out-Null
```

El `describe-tasks` va **antes** de detener las tareas porque guarda el `imageDigest` (`sha256:...`), que es el IOC real.
`:latest` puede apuntar mañana a otra imagen. Si la tarea corre en Fargate, al detenerla se pierde su disco, así que la
evidencia es ese JSON y los logs.

**Rollback:** no aplica, porque es una carga del atacante. Si por error se detuvo una tarea legítima, el servicio ECS la vuelve
a levantar.

## Paso 5. Preservar evidencia

### 5.1 Bucket de evidencia de una sola escritura (Object Lock)

```powershell
aws s3api create-bucket --bucket $EVIDENCIA --region $REGION --create-bucket-configuration LocationConstraint=$REGION --object-lock-enabled-for-bucket
aws s3api put-public-access-block --bucket $EVIDENCIA --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
@'
{ "ObjectLockEnabled": "Enabled", "Rule": { "DefaultRetention": { "Mode": "COMPLIANCE", "Days": 365 } } }
'@ | Set-Content -Encoding ascii "$CARPETA\object-lock.json"
aws s3api put-object-lock-configuration --bucket $EVIDENCIA --object-lock-configuration "file://$CARPETA\object-lock.json"
```

En modo **COMPLIANCE** nadie puede borrar ni cambiar un objeto antes de 365 días, ni siquiera el usuario root. Eso le da valor
legal a la evidencia, y **no tiene vuelta atrás**. Si el área legal pide otro plazo, hay que cambiar `Days` antes de subir nada.
Lo ideal es que este bucket viva en una cuenta de seguridad aparte, fuera del alcance de la cuenta comprometida.

### 5.2 Snapshots de EBS con bloqueo

```powershell
$VOLS = aws ec2 describe-instances --instance-ids $INSTANCE --region $REGION --query "Reservations[0].Instances[0].BlockDeviceMappings[].Ebs.VolumeId" --output text
foreach ($v in ($VOLS -split "\s+" | Where-Object { $_ })) {
  $snap = aws ec2 create-snapshot --volume-id $v --region $REGION --description "$INCIDENT $INSTANCE $v" --tag-specifications "ResourceType=snapshot,Tags=[{Key=incident,Value=$INCIDENT}]" --query SnapshotId --output text
  "$(Get-Date -Format u) $v -> $snap" | Add-Content "$CARPETA\bitacora.txt"
  aws ec2 wait snapshot-completed --snapshot-ids $snap --region $REGION
  aws ec2 lock-snapshot --snapshot-id $snap --lock-mode compliance --cool-off-period 24 --lock-duration 365 --region $REGION
}
```

El snapshot se toma con la instancia encendida y aislada, así el disco queda tal como estaba sin tener que apagarla. El bloqueo
en modo `compliance` impide borrar el snapshot durante 365 días. En las primeras 24 horas (`cool-off-period`) todavía se puede
corregir un error.

### 5.3 Logs y estado a la bóveda

```powershell
$desde = "FECHA_HORA_UTC_DE_T"   # por ejemplo 2026-12-07T01:00:00Z
foreach ($e in "ConsoleLogin","CreateLoginProfile","AttachUserPolicy","CreateAccessKey","AssumeRole","RegisterTaskDefinition","DeleteTrail","StopLogging") {
  aws cloudtrail lookup-events --region $REGION --start-time $desde --lookup-attributes AttributeKey=EventName,AttributeValue=$e | Out-File "$CARPETA\cloudtrail-$e.json"
}
$det = aws guardduty list-detectors --region $REGION --query "DetectorIds[0]" --output text
$ids = aws guardduty list-findings --detector-id $det --region $REGION --query "FindingIds" --output text
aws guardduty get-findings --detector-id $det --region $REGION --finding-ids ($ids -split "\s+") | Out-File "$CARPETA\guardduty-findings.json"
aws iam get-account-authorization-details | Out-File "$CARPETA\iam-estado-completo.json"
aws kms list-grants --key-id alias/prod-data-key --region $REGION | Out-File "$CARPETA\kms-grants.json"
```

`lookup-events` solo trae eventos de gestión de los últimos 90 días. Los 387 `GetObject` son eventos de datos y solo están en el
bucket del trail. Por eso se copian los archivos originales, que traen la firma de integridad de CloudTrail:

```powershell
aws s3 sync "s3://BUCKET_DEL_TRAIL/AWSLogs/$ACCOUNT/CloudTrail/$REGION/AAAA/MM/DD/" "s3://$EVIDENCIA/cloudtrail/$REGION/" --region $REGION
```
```powershell
aws s3 sync "s3://BUCKET_DEL_TRAIL/AWSLogs/$ACCOUNT/CloudTrail-Digest/" "s3://$EVIDENCIA/cloudtrail-digest/" --region $REGION
```

Igual con los VPC Flow Logs del periodo. Al final queda la cadena de custodia: el hash de cada archivo local y la subida a la
bóveda.

```powershell
Get-ChildItem $CARPETA -File | Get-FileHash -Algorithm SHA256 | Select-Object Hash, Path | Export-Csv "$CARPETA\sha256-cadena-custodia.csv" -NoTypeInformation
```
```powershell
aws s3 sync $CARPETA "s3://$EVIDENCIA/estado-local/" --region $REGION
```

La integridad de los logs de CloudTrail se comprueba con `aws cloudtrail validate-logs --trail-arn ARN_DEL_TRAIL --start-time $desde`.

**Rollback:** no tiene, y es a propósito, porque la evidencia bloqueada no se puede borrar. Por eso el plazo de retención se
confirma con el área legal antes del paso 5.1. Guardarla cuesta poco comparado con no tenerla.

---

## Qué NO hacer durante la contención

| Tentación | Por qué no |
|---|---|
| Borrar `svc-monitoring` o sus llaves | Se pierde el enlace entre la llave y su actividad en CloudTrail |
| Terminar la instancia | Se pierden el disco y la memoria. Primero se aísla y se toma el snapshot, y lo demás se decide después |
| Desactivar la CMK `prod-data-key` | Producción se queda sin poder descifrar sus propios datos, y el atacante ya no puede usarla una vez revocadas sus credenciales |
| Avisar por el correo de la cuenta comprometida | El atacante puede estar leyéndolo. Hay que usar un canal fuera de banda |
| Limpiar sin buscar otra persistencia | Antes de cerrar hay que buscar en CloudTrail desde T+00:00 `CreateUser`, `CreateAccessKey`, `CreateRole`, `UpdateAssumeRolePolicy`, `PutUserPolicy`, `CreateFunction`, `ImportKeyPair` y grants nuevos en KMS |

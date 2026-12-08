# Cargar el Threat Intel Set en GuardDuty

La lista está en [`threat-intel-set.txt`](threat-intel-set.txt), en formato `TXT`, con una IP o CIDR por línea.

## Qué entra en la lista

Solo `185.220.101.22`, la IP pública desde la que entró el atacante y hacia la que salieron los datos.

`10.0.2.45` no entra. Es la máquina víctima, no el atacante, y una IP privada en la lista haría que GuardDuty alerte por el tráfico
normal de cualquier VPC con ese rango. El Terraform la rechaza si alguien la agrega.

GuardDuty genera un hallazgo cuando ve tráfico o llamadas a la API desde o hacia una IP de la lista, pero **no bloquea nada**.
El bloqueo se hace con WAF, NACL, grupos de seguridad o SCP, como está en el playbook.

## Lo que dice la documentación de AWS

Revisé [Uploading lists](https://docs.aws.amazon.com/guardduty/latest/ug/guardduty_upload-lists.html) y
[GuardDuty quotas](https://docs.aws.amazon.com/guardduty/latest/ug/guardduty_limits.html) el 7 de diciembre de 2026:

- Se permiten hasta **6** listas por cuenta y región, cada una con hasta **250.000** IPs o CIDR y un archivo de máximo **35 MB**.
- Las listas son **por región**. Hay que cargarla en cada región donde corre GuardDuty, o como mínimo en la principal.
- GuardDuty **no vuelve a leer el archivo solo**. Si el archivo cambia en S3, hay que reactivar la lista.
- Activar, desactivar o borrar una lista tarda unos **15 minutos** en verse reflejado.
- Las listas de IP usan el rol vinculado de GuardDuty (`AWSServiceRoleForAmazonGuardDuty`), y GuardDuty le actualiza la política
  en cada región. Por eso quien carga la lista necesita `iam:PutRolePolicy` e `iam:DeleteRolePolicy` sobre ese rol, además de
  `guardduty:CreateThreatIntelSet`, `guardduty:UpdateThreatIntelSet` y `s3:GetObject` sobre el archivo.
- AWS también tiene *entity lists*, que aceptan dominios. El ejercicio pide una lista de IPs, así que usé ese formato.

## Opción 1: Terraform (la que recomiendo)

La carpeta [`terraform/`](terraform/) es un Terraform aparte del baseline del punto 03. Lee directamente
[`threat-intel-set.txt`](threat-intel-set.txt), así que la lista se mantiene en un solo lugar.

Desde `incident-response\A-iocs\terraform`:

```powershell
terraform init
```
```powershell
terraform plan "-var-file=iocs.tfvars"
```

Crea dos recursos: el objeto con la lista, en un bucket que ya existe, y el `aws_guardduty_threatintelset`. Algunas decisiones:

- **El nombre del objeto lleva el hash del contenido.** Cuando la lista cambia, cambia también la ruta del set y GuardDuty la lee
  de nuevo en el mismo `apply`. De otro modo seguiría usando la lista vieja hasta que alguien reactivara el set.
- **El `plan` falla si la lista está mal**: si está vacía, si una línea no es una IP o un CIDR, o si hay una IP privada. Lo probé
  con `10.0.2.45` y con una línea de texto ([`evidencia/terraform-plan-negativo.txt`](terraform/evidencia/terraform-plan-negativo.txt)).
- **Cifrado SSE-S3 y no una CMK.** Son IPs públicas, nada sensible, y así el rol de GuardDuty no necesita `kms:Decrypt`.
- **Usa el detector que ya existe.** En una cuenta real lo busca con un data source. Sin cuenta, `iocs.tfvars` trae un
  `detector_id` de ejemplo.
- **Estado local**, porque es un artefacto del incidente. En una cuenta real le pondría un backend S3 como el del baseline.

Sin cuenta AWS, `validate` pasa, el `plan` muestra 2 recursos y Checkov no reporta fallos. Las salidas están en
[`terraform/evidencia/`](terraform/evidencia/).

En la operación del día a día, este recurso debería estar en el módulo de monitoreo del baseline, con una lista por entorno.
Lo dejé aparte para no tocar la entrega del punto 03.

Para una cuenta real hay que poner `offline_mode = false`, el bucket real en `bucket_name` y quitar `detector_id`.

## Opción 2: AWS CLI

La región principal es `us-east-2`. Cambia `NOMBRE_BUCKET` por el bucket de logs o de seguridad de la cuenta.

1. Subir la lista:

```powershell
aws s3 cp threat-intel-set.txt s3://NOMBRE_BUCKET/guardduty/threat-intel/fleetpay-iocs.txt --sse AES256 --region us-east-2
```

2. Buscar el detector de la región:

```powershell
$det = aws guardduty list-detectors --region us-east-2 --query "DetectorIds[0]" --output text
```

3. Crear el set y activarlo:

```powershell
aws guardduty create-threat-intel-set --detector-id $det --name fleetpay-iocs --format TXT --location https://s3.amazonaws.com/NOMBRE_BUCKET/guardduty/threat-intel/fleetpay-iocs.txt --activate --region us-east-2
```

4. Cuando cambie la lista, subir el archivo nuevo como en el paso 1 y reactivar el set:

```powershell
$set = aws guardduty list-threat-intel-sets --detector-id $det --region us-east-2 --query "ThreatIntelSetIds[0]" --output text
```
```powershell
aws guardduty update-threat-intel-set --detector-id $det --threat-intel-set-id $set --activate --region us-east-2
```

5. Comprobar el estado:

```powershell
aws guardduty get-threat-intel-set --detector-id $det --threat-intel-set-id $set --region us-east-2 --query "[Name,Status,Location]"
```

Tiene que quedar en `ACTIVE`. Si queda en `ERROR`, casi siempre es que el rol de GuardDuty no puede leer el objeto, por la
política del bucket o porque está cifrado con una CMK que no le da acceso.

Para las demás regiones con GuardDuty se repiten los pasos 2 a 5 con otro `--region`, apuntando al mismo archivo.

## Rollback

```powershell
aws guardduty update-threat-intel-set --detector-id $det --threat-intel-set-id $set --no-activate --region us-east-2
```

Al desactivarlo dejan de salir hallazgos nuevos, pero el set sigue ahí. Para borrarlo del todo está
`aws guardduty delete-threat-intel-set`. Con Terraform, `terraform destroy "-var-file=iocs.tfvars"` borra el set y el objeto.

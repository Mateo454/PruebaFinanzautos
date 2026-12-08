# terraform-implementations

Aquí se llaman los módulos de [`../terraform-modules`](../terraform-modules) y se corre el `plan`.
El mismo código sirve para tres entornos: **dev**, **staging** y **prod**. Lo único que cambia entre ellos son sus valores y su estado.

```
fleetsec/
├─ main.tf, variables.tf, outputs.tf, providers.tf   código compartido por los tres entornos
├─ versions.tf                                        versiones y backend S3 (vacío: cada entorno aporta el suyo)
├─ environments/
│  ├─ dev/       valores.tfvars  backend.hcl
│  ├─ staging/   valores.tfvars  backend.hcl
│  └─ prod/      valores.tfvars  backend.hcl
└─ evidencias/{dev,staging,prod}/                     salidas de validate, plan y checkov de cada entorno
```

Región principal: **Ohio (us-east-2)**, zonas `us-east-2a`, `2b` y `2c`. CloudFront y su ACL de WAF van en us-east-1
porque AWS no permite otra región; por eso esa ACL tiene su propia CMK de logs en Virginia.

## Qué cambia entre entornos

Los controles de seguridad (cifrado, WAF, Multi-AZ, CloudTrail, Config, Security Hub, NACL, Object Lock) son los mismos en los tres.
Cambian el tamaño, la retención, la red y las personas notificadas.

| | dev | staging | prod |
|---|---|---|---|
| Cuenta AWS (ejemplo) | `111111111111` | `222222222222` | `123456789012` |
| CIDR de la VPC | `10.10.0.0/16` | `10.30.0.0/16` | `10.20.0.0/16` |
| RDS | `db.t4g.medium`, 50 a 100 GiB | `db.t4g.large`, 100 a 300 GiB | `db.m6g.large`, 200 a 1000 GiB |
| API / worker (tareas) | 1 / 1 | 2 / 1 | 3 / 2 |
| CPU y memoria por tarea | 256 / 512 | 512 / 1024 | 512 / 1024 |
| Object Lock de logs | 1 día | 30 días | 365 días |
| Flow Logs | 30 días | 90 días | 365 días |
| Logs del ALB | 30 días | 90 días | 365 días |
| GuardDuty | solo us-east-2 | 17 regiones | 17 regiones |
| Clasificación de datos | internal | confidential | confidential |
| Plan (recursos) | 170 | 235 | 235 |

dev tiene menos recursos solo por GuardDuty (1 región en vez de 17, 4 recursos por región) y un correo de alerta menos.
Cada entorno va en su **propia cuenta AWS** (ISO 27001 A.8.31, separación de entornos) y con rangos de red distintos por si algún día se conectan.

## Cómo se corre

Dos comandos por entorno, desde la carpeta `fleetsec`. Ejemplo con prod (cambia `prod` por `dev` o `staging`):

```powershell
cd terraform-implementations\fleetsec
```
```powershell
terraform init -reconfigure "-backend-config=environments/prod/backend.hcl"
```
```powershell
terraform plan "-var-file=environments/prod/valores.tfvars"
```

- `init` conecta Terraform con el bucket de estado del entorno. Hay que repetirlo cada vez que cambies de entorno, por eso lleva `-reconfigure`. Si sigues en el mismo entorno no hace falta.
- `plan` carga los valores del entorno. `apply` y `destroy` se usan igual: `terraform apply "-var-file=environments/prod/valores.tfvars"`.
- En PowerShell las comillas son necesarias. Sin ellas, `-var-file=environments/prod/valores.tfvars` se parte en el punto y sale `Too many command line arguments`.
- Ningún archivo de valores se carga solo (no hay `terraform.tfvars` ni `*.auto.tfvars`) y el backend está vacío a propósito. Si olvidas el `init` o el `-var-file`, Terraform falla o te pregunta en lugar de planear el entorno equivocado. Antes de un `apply` en prod, revisa que el último `init` haya sido el de prod.

### Probar sin cuenta AWS

Con los datos de ejemplo los buckets de estado no existen y un `terraform init` normal falla. Para planear sin cuenta,
cambia el backend por uno local mientras pruebas:

```powershell
@'
terraform {
  backend "local" {}
}
'@ | Set-Content -Encoding ascii backend_local_override.tf
```
```powershell
terraform init -reconfigure
```
```powershell
terraform plan "-var-file=environments/prod/valores.tfvars"
```
```powershell
Remove-Item backend_local_override.tf, terraform.tfstate* -ErrorAction SilentlyContinue
```

`backend_local_override.tf` tiene que ir en varias líneas (en una sola Terraform da `Argument definition required`) y ya está en `.gitignore`.
Sirve solo para `plan`, porque sin cuenta no hay dónde aplicar. Si solo quieres validar, sin abrir ningún backend:

```powershell
terraform init -backend=false -reconfigure
```
```powershell
terraform validate
```

## Estado remoto (un bucket por entorno)

| Entorno | Bucket (inventado) | CMK |
|---|---|---|
| dev | `fleetsec-dev-tfstate-111111111111` | `alias/fleetsec-dev-tfstate` |
| staging | `fleetsec-staging-tfstate-222222222222` | `alias/fleetsec-staging-tfstate` |
| prod | `fleetsec-prod-tfstate-123456789012` | `alias/fleetsec-prod-tfstate` |

Todos usan cifrado, bloqueo nativo (`use_lockfile`, sin DynamoDB) y la clave `fleetsec/<entorno>/terraform.tfstate`.
La configuración de cada uno está en `environments/<entorno>/backend.hcl`.

### Crear el bucket de un entorno

El bucket y su llave tienen que existir **antes** del primer `init`. Este código no los crea a propósito: si el estado
viviera en un bucket creado por el mismo Terraform, la primera vez no habría dónde guardarlo. Se crean a mano, una vez
por cuenta. Este es el ejemplo para dev; para los demás cambia el nombre y la cuenta:

```powershell
aws s3api create-bucket --bucket fleetsec-dev-tfstate-111111111111 --region us-east-2 --create-bucket-configuration LocationConstraint=us-east-2
```
```powershell
aws s3api put-bucket-versioning --bucket fleetsec-dev-tfstate-111111111111 --versioning-configuration Status=Enabled
```
```powershell
aws s3api put-public-access-block --bucket fleetsec-dev-tfstate-111111111111 --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

También hace falta una CMK con el alias de la tabla anterior, y que solo el rol que corre Terraform pueda entrar al bucket.
Ese rol necesita `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` (por el archivo de bloqueo `.tflock`) y `s3:ListBucket`,
además de `kms:Encrypt`, `kms:Decrypt` y `kms:GenerateDataKey` sobre la llave.

## Resultados de la última corrida

Salidas completas en `fleetsec/evidencias/<entorno>/`.

| Entorno | validate | plan | Checkov (aprobados / fallidos / omitidos) |
|---|---|---|---|
| dev | válido | 170 a crear, 0 errores | 497 / 1 / 30 |
| staging | válido | 235 a crear, 0 errores | 513 / 1 / 46 |
| prod | válido | 235 a crear, 0 errores | 514 / 0 / 46 |

En dev y staging solo falla `CKV_AWS_338`, porque los Flow Logs se guardan 30 y 90 días en vez de un año. Es una decisión
de costo. Si prefieres que Checkov quede en cero en los tres, pon `flow_log_retention_days = 365` en esos archivos.
Cada omisión de Checkov tiene su motivo escrito junto al recurso.

Checkov se corre con Docker, sin instalar nada (cambia `prod` por el entorno que quieras revisar):

```powershell
docker run --rm -v "${PWD}\..\..:/work:ro" bridgecrew/checkov:latest -d /work/terraform-implementations/fleetsec --var-file /work/terraform-implementations/fleetsec/environments/prod/valores.tfvars --framework terraform --compact --quiet
```

## Antes de aplicar en una cuenta real

1. En el `valores.tfvars` del entorno, pon `offline_mode = false` y cambia `account_id`, los certificados ACM (el del ALB en Ohio y el de CloudFront en us-east-1), los dominios, los correos, las IP de VPN y las imágenes.
2. Crea el bucket y la CMK del estado de ese entorno (sección anterior). Si usas otros nombres, cámbialos en su `backend.hcl`.
3. Crea primero los repositorios ECR (`fleetsec-api` y `fleetsec-worker`) en la cuenta del entorno.
4. `object_lock_retention_days` no se puede deshacer (COMPLIANCE). En prod está en 365, así que confirma el plazo antes del primer `apply`.
5. Aplica en orden: dev, luego staging y al final prod. Lo que no funcione en dev no debe llegar a prod.

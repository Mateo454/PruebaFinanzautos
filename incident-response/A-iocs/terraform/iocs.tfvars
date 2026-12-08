# Valores del incidente FleetPay. La cuenta y el bucket son de ejemplo.
region       = "us-east-2"
offline_mode = true # false en una cuenta real
incident_id  = "ir-2026-fleetpay"
ioc_file     = "../threat-intel-set.txt"

bucket_name = "fleetpay-security-artifacts-123456789012"

# Sin cuenta no hay detector que buscar, así que va un ID de ejemplo.
# En una cuenta real se quita esta línea y Terraform encuentra el detector.
detector_id = "12abc34d567e8fa901bc2d34e56789f0"

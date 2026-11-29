# ============================================================
# SUITE NO + SILENCIO — Portal de Denuncias
# Municipalidad de Cerro Navia · Oficina de las Mujeres
# https://github.com/olenchile/suite-no-mas-silencio
# ============================================================

## 🌐 URLs en Producción

| Servicio | URL |
|----------|-----|
| **Portal Víctimas** | https://d2ygbqvm7vc3ri.cloudfront.net |
| **Panel Admin** | https://d2ygbqvm7vc3ri.cloudfront.net/reportes/ |
| **API Reportes** | https://1fowb5tlw8.execute-api.us-east-1.amazonaws.com/reportes |

---

## 📁 Estructura del Proyecto

```
suite-no-mas-silencio/
├── index.html                  # Portal público (víctimas)
├── reportes/
│   └── index.html              # Panel admin privado (PIN protegido)
├── assets/
│   └── images/
│       └── logo.png            # Logo oficial No + Silencio
├── lambda/
│   └── index.mjs               # AWS Lambda — API de reportes (Node.js 20.x)
├── deploy-s3.sh                # Script completo de deploy S3 + CloudFront
└── README.md
```

---

## 🏗️ Arquitectura AWS (100% Free Tier)

```
Usuario
  └─► CloudFront HTTPS (d2ygbqvm7vc3ri.cloudfront.net)
        ├─► /             → S3: index.html        (portal víctimas)
        └─► /reportes/    → S3: reportes/index.html (panel admin)

                    ↕ fetch API
API Gateway (1fowb5tlw8.execute-api.us-east-1.amazonaws.com)
  └─► Lambda (no-mas-silencio-reportes · Node.js 20.x)
        └─► DynamoDB (no-mas-silencio-reportes)
```

| Servicio | Recurso AWS | Free Tier |
|----------|-------------|-----------|
| **Frontend** | S3 `no-mas-silencio` | 5 GB / 20K req/mes |
| **CDN + HTTPS** | CloudFront `E1JAVKQT0EK3QY` | 1 TB / 10M req/mes |
| **API** | API Gateway `1fowb5tlw8` | 1M req/mes (12 meses) |
| **Lógica** | Lambda `no-mas-silencio-reportes` | 1M inv/mes · forever |
| **Base de datos** | DynamoDB `no-mas-silencio-reportes` | 25 GB · forever |

**Costo estimado:** ~$0 durante free tier / <$0.50 USD/mes después

---

## 🔑 Acceso Panel Admin

- **URL:** https://d2ygbqvm7vc3ri.cloudfront.net/reportes/
- **PIN:** `3349`
- Funciones: listar reportes, filtrar por estado, expandir detalle, marcar como gestionado

---

## 📋 Flujo de Denuncia

```
1. Nombre (obligatorio)
2. Tipo: Abuso / Acoso / Violación
3. Edad
4. Descripción (opcional)
5. Decisión familiar:
   - Ella misma lo cuenta
   - El equipo municipal lo informa → Nombre + +569 + WhatsApp/Llamada del familiar
   - Por ahora no quiere decirle a su familia
6. Canal de contacto propio (opcional):
   - WhatsApp: +569XXXXXXXX
   - Llamada: +569XXXXXXXX
→ Guardado en DynamoDB con todos los campos
```

---

## 🚀 Deploy y Actualización

### Pre-requisitos
```bash
# AWS CLI v2 instalado y configurado
aws configure
# AWS Access Key ID:     [tu key]
# AWS Secret Access Key: [tu secret]
# Default region:        us-east-1
```

### Deploy completo (primera vez)
```bash
chmod +x deploy-s3.sh
./deploy-s3.sh
```

### Re-deploy (actualizaciones)
```bash
# Actualizar solo el portal de víctimas
aws s3 cp index.html s3://no-mas-silencio/index.html \
  --cache-control "no-cache, no-store, must-revalidate" \
  --content-type "text/html; charset=utf-8"

# Actualizar panel admin
aws s3 cp reportes/index.html s3://no-mas-silencio/reportes/index.html \
  --cache-control "no-cache, no-store, must-revalidate" \
  --content-type "text/html; charset=utf-8"

# Invalidar caché CloudFront
aws cloudfront create-invalidation \
  --distribution-id E1JAVKQT0EK3QY \
  --paths "/*"
```

### Actualizar Lambda (lógica de API)
```bash
cd lambda
zip -r ../lambda.zip index.mjs
aws lambda update-function-code \
  --function-name no-mas-silencio-reportes \
  --zip-file fileb://../lambda.zip \
  --region us-east-1
```

### Limpiar base de datos (DynamoDB)
```bash
aws dynamodb scan \
  --table-name no-mas-silencio-reportes \
  --region us-east-1 \
  --query "Items[*].id.S" \
  --output text | tr '\t' '\n' | while read id; do
    [ -z "$id" ] && continue
    aws dynamodb delete-item \
      --table-name no-mas-silencio-reportes \
      --key "{\"id\":{\"S\":\"${id}\"}}" \
      --region us-east-1
done
```

---

## 🔌 API Endpoints

| Método | Endpoint | Descripción |
|--------|----------|-------------|
| `POST` | `/reportes` | Crear nuevo reporte |
| `GET` | `/reportes?pin=3349` | Listar todos los reportes (admin) |
| `PUT` | `/reportes?pin=3349` | Marcar reporte como leído |

### Ejemplo POST
```bash
curl -X POST "https://1fowb5tlw8.execute-api.us-east-1.amazonaws.com/reportes" \
  -H "Content-Type: application/json" \
  -d '{
    "nombre_victima": "María",
    "tipo": "Acoso",
    "edad": "17",
    "descripcion": "Descripción del caso",
    "apoyo_familiar": "La usuaria prefiere contarle ella misma a su familia",
    "familiar_nombre": "",
    "familiar_telefono": "",
    "familiar_canal": "",
    "contacto_medio": "WhatsApp: +56912345678",
    "canal_preferido": "whatsapp"
  }'
```

---

## 🛡️ Privacidad y Seguridad

- Sin cookies ni tracking de ningún tipo
- Botón **"Salida rápida"** redirige a Google en 1 clic
- Panel admin protegido por PIN (variable de entorno en Lambda)
- Datos guardados solo en DynamoDB (cuenta AWS privada)
- HTTPS forzado vía CloudFront

### Cambiar PIN admin
```bash
aws lambda update-function-configuration \
  --function-name no-mas-silencio-reportes \
  --environment Variables="{ADMIN_PIN=NUEVO_PIN}" \
  --region us-east-1
```

---

## 🖥️ Desarrollo Local

```bash
# Python (sin instalación)
cd suite-no-mas-silencio
python3 -m http.server 3001
# → http://localhost:3001

# Node.js
npx serve . -p 3001
```

---

## 📦 Recursos AWS creados

| Recurso | ID / Nombre |
|---------|-------------|
| S3 Bucket | `no-mas-silencio` |
| CloudFront Distribution | `E1JAVKQT0EK3QY` |
| CloudFront Domain | `d2ygbqvm7vc3ri.cloudfront.net` |
| API Gateway | `1fowb5tlw8` |
| Lambda Function | `no-mas-silencio-reportes` |
| DynamoDB Table | `no-mas-silencio-reportes` |
| IAM Role | `no-mas-silencio-lambda-role` |
| AWS Account | `261043368978` |
| AWS User | `olen-cli` |
| Region | `us-east-1` |

---

## 📄 Licencia

Proyecto municipal · Municipalidad de Cerro Navia · Oficina de las Mujeres.  
Uso exclusivo institucional. No distribuir sin autorización.

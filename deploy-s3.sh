#!/usr/bin/env bash
# =============================================================
# Deploy → AWS S3 + CloudFront
# Proyecto: no-mas-silencio
# Requisitos: aws-cli v2 configurado con credenciales válidas
# Uso: chmod +x deploy-s3.sh && ./deploy-s3.sh
# =============================================================

set -euo pipefail

# ── CONFIGURACIÓN ────────────────────────────────────────────
BUCKET_NAME="no-mas-silencio"
AWS_REGION="us-east-1"
SOURCE_DIR="."
# ─────────────────────────────────────────────────────────────

echo ""
echo "╔══════════════════════════════════════════╗"
echo "║     No + Silencio — Deploy AWS           ║"
echo "╚══════════════════════════════════════════╝"
echo ""

# ── PASO 1: Crear bucket S3 si no existe ────────────────────
echo "📦 [1/5] Verificando bucket S3: ${BUCKET_NAME}..."
if ! aws s3api head-bucket --bucket "${BUCKET_NAME}" 2>/dev/null; then
  echo "  → Creando bucket ${BUCKET_NAME} en ${AWS_REGION}..."
  if [ "${AWS_REGION}" = "us-east-1" ]; then
    aws s3api create-bucket \
      --bucket "${BUCKET_NAME}" \
      --region "${AWS_REGION}"
  else
    aws s3api create-bucket \
      --bucket "${BUCKET_NAME}" \
      --region "${AWS_REGION}" \
      --create-bucket-configuration LocationConstraint="${AWS_REGION}"
  fi
  echo "  ✅ Bucket creado."
else
  echo "  ✅ Bucket ya existe."
fi

# ── PASO 2: Configurar acceso público para CloudFront ────────
echo ""
echo "🔓 [2/5] Configurando permisos del bucket..."
aws s3api put-public-access-block \
  --bucket "${BUCKET_NAME}" \
  --public-access-block-configuration \
  "BlockPublicAcls=false,IgnorePublicAcls=false,BlockPublicPolicy=false,RestrictPublicBuckets=false"

aws s3api put-bucket-policy \
  --bucket "${BUCKET_NAME}" \
  --policy "{
    \"Version\": \"2012-10-17\",
    \"Statement\": [{
      \"Sid\": \"PublicReadGetObject\",
      \"Effect\": \"Allow\",
      \"Principal\": \"*\",
      \"Action\": \"s3:GetObject\",
      \"Resource\": \"arn:aws:s3:::${BUCKET_NAME}/*\"
    }]
  }"

aws s3 website "s3://${BUCKET_NAME}" \
  --index-document index.html \
  --error-document index.html

echo "  ✅ Permisos configurados."

# ── PASO 3: Subir archivos ───────────────────────────────────
echo ""
echo "🚀 [3/5] Subiendo archivos al bucket..."

# Assets con cache largo (1 año)
aws s3 sync "${SOURCE_DIR}/assets" "s3://${BUCKET_NAME}/assets" \
  --region "${AWS_REGION}" \
  --cache-control "public, max-age=31536000, immutable" \
  --delete

# HTML sin cache (siempre fresco)
aws s3 cp "${SOURCE_DIR}/index.html" "s3://${BUCKET_NAME}/index.html" \
  --region "${AWS_REGION}" \
  --cache-control "no-cache, no-store, must-revalidate" \
  --content-type "text/html; charset=utf-8"

echo "  ✅ Archivos subidos."

# ── PASO 4: Crear distribución CloudFront si no existe ───────
echo ""
echo "⚡ [4/5] Configurando CloudFront..."

S3_ORIGIN="${BUCKET_NAME}.s3-website-${AWS_REGION}.amazonaws.com"

# Buscar distribución existente con el origen de este bucket
EXISTING_DIST=$(aws cloudfront list-distributions \
  --query "DistributionList.Items[?Origins.Items[0].DomainName=='${S3_ORIGIN}'].Id" \
  --output text 2>/dev/null || echo "")

if [ -z "${EXISTING_DIST}" ] || [ "${EXISTING_DIST}" = "None" ]; then
  echo "  → Creando nueva distribución CloudFront para: ${S3_ORIGIN}"

  DIST_CONFIG=$(cat <<EOF
{
  "CallerReference": "no-mas-silencio-$(date +%s)",
  "Comment": "No + Silencio - Cerro Navia",
  "DefaultRootObject": "index.html",
  "Origins": {
    "Quantity": 1,
    "Items": [{
      "Id": "S3-${BUCKET_NAME}",
      "DomainName": "${S3_ORIGIN}",
      "CustomOriginConfig": {
        "HTTPPort": 80,
        "HTTPSPort": 443,
        "OriginProtocolPolicy": "http-only"
      }
    }]
  },
  "DefaultCacheBehavior": {
    "TargetOriginId": "S3-${BUCKET_NAME}",
    "ViewerProtocolPolicy": "redirect-to-https",
    "CachePolicyId": "658327ea-f89d-4fab-a63d-7e88639e58f6",
    "Compress": true
  },
  "CustomErrorResponses": {
    "Quantity": 1,
    "Items": [{
      "ErrorCode": 404,
      "ResponseCode": "200",
      "ResponsePagePath": "/index.html",
      "ErrorCachingMinTTL": 0
    }]
  },
  "Enabled": true,
  "HttpVersion": "http2",
  "PriceClass": "PriceClass_100"
}
EOF
)

  DIST_OUTPUT=$(aws cloudfront create-distribution \
    --distribution-config "${DIST_CONFIG}")

  CLOUDFRONT_ID=$(echo "${DIST_OUTPUT}" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['Distribution']['Id'])")
  CLOUDFRONT_URL=$(echo "${DIST_OUTPUT}" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['Distribution']['DomainName'])")

  echo "  ✅ Distribución creada: ${CLOUDFRONT_ID}"
  echo "  🌐 URL CloudFront: https://${CLOUDFRONT_URL}"

  # Guardar el ID para futuros deploys
  echo "${CLOUDFRONT_ID}" > .cloudfront-id
  echo "${CLOUDFRONT_URL}" > .cloudfront-url

else
  CLOUDFRONT_ID="${EXISTING_DIST}"
  echo "  ✅ Distribución existente: ${CLOUDFRONT_ID}"

  # ── PASO 5: Invalidar caché CloudFront ─────────────────────
  echo ""
  echo "🔄 [5/5] Invalidando caché CloudFront..."
  aws cloudfront create-invalidation \
    --distribution-id "${CLOUDFRONT_ID}" \
    --paths "/*"
  echo "  ✅ Caché invalidado."

  # Leer URL guardada
  if [ -f ".cloudfront-url" ]; then
    CLOUDFRONT_URL=$(cat .cloudfront-url)
  else
    CLOUDFRONT_URL=$(aws cloudfront get-distribution \
      --id "${CLOUDFRONT_ID}" \
      --query "Distribution.DomainName" \
      --output text)
    echo "${CLOUDFRONT_URL}" > .cloudfront-url
  fi
fi

# ── RESUMEN ──────────────────────────────────────────────────
echo ""
echo "╔══════════════════════════════════════════════════════╗"
echo "║  ✅  Deploy completado exitosamente                  ║"
echo "╠══════════════════════════════════════════════════════╣"
echo "║  S3 (origen):   http://${BUCKET_NAME}.s3-website-${AWS_REGION}.amazonaws.com"
if [ -n "${CLOUDFRONT_URL:-}" ]; then
echo "║  CloudFront:    https://${CLOUDFRONT_URL}"
fi
echo "╚══════════════════════════════════════════════════════╝"
echo ""
echo "  ⏳ Si es la primera distribución, CloudFront tarda ~15 min en propagarse."
echo ""

#!/bin/bash
# launch_ec2.sh — Lanza una instancia EC2 con el buscador de memes.
# Uso: ./deploy/launch_ec2.sh
#
# Requisitos: AWS CLI instalado y configurado (aws configure)

set -e

# ── Configuración ─────────────────────────────────────────────────────────────
REGION="us-east-1"
INSTANCE_TYPE="t2.micro"
KEY_NAME="meme-finder-key"
SG_NAME="meme-finder-sg"
INSTANCE_TAG="meme-finder-instance"
# ─────────────────────────────────────────────────────────────────────────────

# Advertencia si alguien cambia el tipo de instancia — protección del Free Tier
if [ "$INSTANCE_TYPE" != "t2.micro" ]; then
    echo "⚠️  ADVERTENCIA: Estás usando '$INSTANCE_TYPE' en vez de 't2.micro'."
    echo "    Esto puede generar cargos fuera del Free Tier de AWS."
    read -rp "    ¿Continuar de todas formas? [s/N] " confirm
    [[ "$confirm" != "s" && "$confirm" != "S" ]] && { echo "Cancelado."; exit 1; }
fi

# Ruta al script de user-data (relativa a este archivo)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP_SCRIPT="$SCRIPT_DIR/setup.sh"

if [ ! -f "$SETUP_SCRIPT" ]; then
    echo "❌ No encuentro setup.sh en $SCRIPT_DIR"
    exit 1
fi

echo ""
echo "┌─────────────────────────────────────────────────────────┐"
echo "│          🚀  Lanzando Meme Finder en AWS EC2            │"
echo "└─────────────────────────────────────────────────────────┘"
echo ""

# ── 1. Verificar credenciales AWS ─────────────────────────────────────────────
echo "→ Verificando credenciales AWS..."
if ! CALLER=$(aws sts get-caller-identity --region "$REGION" --output text --query 'Account' 2>/dev/null); then
    echo "❌ AWS CLI no está configurado. Ejecuta 'aws configure' o usa --profile."
    exit 1
fi
echo "  ✓ Cuenta AWS: $CALLER"

# ── 2. Crear o reutilizar Security Group ─────────────────────────────────────
echo "→ Configurando Security Group '$SG_NAME'..."
SG_ID=$(aws ec2 describe-security-groups \
    --filters "Name=group-name,Values=$SG_NAME" \
    --query "SecurityGroups[0].GroupId" \
    --output text \
    --region "$REGION" 2>/dev/null)

if [ "$SG_ID" = "None" ] || [ -z "$SG_ID" ]; then
    SG_ID=$(aws ec2 create-security-group \
        --group-name "$SG_NAME" \
        --description "Meme Finder - puertos SSH (22) y HTTP (80)" \
        --region "$REGION" \
        --query "GroupId" \
        --output text)

    # Abrir puerto 22 (SSH) y 80 (HTTP)
    aws ec2 authorize-security-group-ingress \
        --group-id "$SG_ID" --protocol tcp --port 22 --cidr 0.0.0.0/0 \
        --region "$REGION" > /dev/null
    aws ec2 authorize-security-group-ingress \
        --group-id "$SG_ID" --protocol tcp --port 80 --cidr 0.0.0.0/0 \
        --region "$REGION" > /dev/null

    echo "  ✓ Security Group creado: $SG_ID"
else
    echo "  ✓ Reutilizando Security Group existente: $SG_ID"
fi

# ── 3. Crear o reutilizar Key Pair ────────────────────────────────────────────
PEM_FILE="${KEY_NAME}.pem"

if [ -f "$PEM_FILE" ]; then
    echo "→ Encontré '$PEM_FILE' existente."
    read -rp "  ¿Reutilizarlo? [S/n] " reuse
    if [[ "$reuse" = "n" || "$reuse" = "N" ]]; then
        rm -f "$PEM_FILE"
        aws ec2 delete-key-pair --key-name "$KEY_NAME" --region "$REGION" 2>/dev/null || true
        echo "  Key Pair eliminado. Creando uno nuevo..."
    fi
fi

if [ ! -f "$PEM_FILE" ]; then
    echo "→ Creando Key Pair '$KEY_NAME'..."
    aws ec2 create-key-pair \
        --key-name "$KEY_NAME" \
        --query "KeyMaterial" \
        --output text \
        --region "$REGION" > "$PEM_FILE"
    chmod 400 "$PEM_FILE"
    echo "  ✓ Key guardada en '$PEM_FILE'"
else
    echo "  ✓ Usando key existente '$PEM_FILE'"
fi

# ── 4. Obtener AMI más reciente de Amazon Linux 2023 ─────────────────────────
echo "→ Buscando AMI de Amazon Linux 2023..."
AMI_ID=$(aws ec2 describe-images \
    --owners amazon \
    --filters \
        "Name=name,Values=al2023-ami-2023*-x86_64" \
        "Name=state,Values=available" \
    --query "sort_by(Images, &CreationDate)[-1].ImageId" \
    --output text \
    --region "$REGION")
echo "  ✓ AMI: $AMI_ID"

# ── 5. Lanzar la instancia con setup.sh como user-data ───────────────────────
# Comprimimos el script con gzip — el límite de user-data es 16KB y el script
# embebe todo el código, así que lo comprimimos antes de enviarlo. EC2 lo
# descomprime automáticamente al arrancar.
echo "→ Lanzando instancia $INSTANCE_TYPE..."
SETUP_GZ=$(mktemp /tmp/meme-finder-setup.XXXXXX.gz)
gzip -c "$SETUP_SCRIPT" > "$SETUP_GZ"

INSTANCE_ID=$(aws ec2 run-instances \
    --image-id "$AMI_ID" \
    --instance-type "$INSTANCE_TYPE" \
    --key-name "$KEY_NAME" \
    --security-group-ids "$SG_ID" \
    --user-data "fileb://$SETUP_GZ" \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$INSTANCE_TAG}]" \
    --query "Instances[0].InstanceId" \
    --output text \
    --region "$REGION")

rm -f "$SETUP_GZ"
echo "  ✓ Instancia lanzada: $INSTANCE_ID"

# ── 6. Esperar estado "running" ───────────────────────────────────────────────
echo "→ Esperando que la instancia esté corriendo..."
while true; do
    STATE=$(aws ec2 describe-instances \
        --instance-ids "$INSTANCE_ID" \
        --query "Reservations[0].Instances[0].State.Name" \
        --output text \
        --region "$REGION")
    [ "$STATE" = "running" ] && break
    echo "  Estado: $STATE... esperando 5s"
    sleep 5
done
echo "  ✓ Instancia corriendo"

# ── 7. Obtener IP pública ─────────────────────────────────────────────────────
PUBLIC_IP=$(aws ec2 describe-instances \
    --instance-ids "$INSTANCE_ID" \
    --query "Reservations[0].Instances[0].PublicIpAddress" \
    --output text \
    --region "$REGION")
echo "  ✓ IP pública: $PUBLIC_IP"

# ── 8. Polling al health endpoint (máximo 2 minutos) ─────────────────────────
echo "→ Esperando que la app esté lista (máx. 2 min)..."
TIMEOUT=120
ELAPSED=0
APP_READY=false

while [ $ELAPSED -lt $TIMEOUT ]; do
    if curl -sf "http://$PUBLIC_IP/health" > /dev/null 2>&1; then
        APP_READY=true
        break
    fi
    echo "  No responde aún... (${ELAPSED}s/${TIMEOUT}s)"
    sleep 10
    ELAPSED=$((ELAPSED + 10))
done

echo ""

if [ "$APP_READY" = true ]; then
    # ── 9. Mensaje de éxito ───────────────────────────────────────────────────
    echo "╔══════════════════════════════════════════════════════════╗"
    echo "║  ✅  MEME FINDER ESTÁ VIVO                              ║"
    echo "╠══════════════════════════════════════════════════════════╣"
    echo "║                                                          ║"
    printf "║  🌐  http://%-42s ║\n" "$PUBLIC_IP"
    printf "║  🔑  ssh -i %s ec2-user@%-22s ║\n" "$PEM_FILE" "$PUBLIC_IP"
    echo "║                                                          ║"
    echo "║  Para limpiar todo al final:                             ║"
    echo "║  ./deploy/cleanup.sh                                     ║"
    echo "║                                                          ║"
    echo "╚══════════════════════════════════════════════════════════╝"
else
    echo "⚠️  Timeout: la instancia tardó más de ${TIMEOUT}s en responder."
    echo "   La app puede seguir configurándose. Para ver qué pasó:"
    echo ""
    echo "   ssh -i $PEM_FILE ec2-user@$PUBLIC_IP \\"
    echo "     'sudo cat /var/log/meme-finder-setup.log'"
    echo ""
    echo "   O prueba la URL en unos minutos: http://$PUBLIC_IP"
fi

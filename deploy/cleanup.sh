#!/bin/bash
# cleanup.sh — Elimina todos los recursos AWS del demo.
# Uso: ./deploy/cleanup.sh
#
# Elimina: instancia EC2, Security Group, Key Pair (AWS y archivo .pem local)

set -e

# ── Configuración ─────────────────────────────────────────────────────────────
REGION="us-east-1"
KEY_NAME="meme-finder-key"
SG_NAME="meme-finder-sg"
INSTANCE_TAG="meme-finder-instance"
PEM_FILE="${KEY_NAME}.pem"
# ─────────────────────────────────────────────────────────────────────────────

echo ""
echo "⚠️  Esto eliminará permanentemente:"
echo "   • La instancia EC2 con tag Name=$INSTANCE_TAG"
echo "   • El Security Group '$SG_NAME'"
echo "   • El Key Pair '$KEY_NAME' (en AWS y el archivo .pem local)"
echo ""
read -rp "¿Eliminar todos los recursos? [s/N] " confirm

if [[ "$confirm" != "s" && "$confirm" != "S" ]]; then
    echo "Cancelado. No se eliminó nada."
    exit 0
fi

echo ""
ELIMINADOS=()

# ── Terminar instancia EC2 ────────────────────────────────────────────────────
echo "→ Buscando instancia con tag Name=$INSTANCE_TAG..."
INSTANCE_ID=$(aws ec2 describe-instances \
    --filters \
        "Name=tag:Name,Values=$INSTANCE_TAG" \
        "Name=instance-state-name,Values=running,stopped,stopping,pending" \
    --query "Reservations[0].Instances[0].InstanceId" \
    --output text \
    --region "$REGION" 2>/dev/null || echo "None")

if [ "$INSTANCE_ID" != "None" ] && [ -n "$INSTANCE_ID" ]; then
    echo "  Terminando instancia $INSTANCE_ID..."
    aws ec2 terminate-instances --instance-ids "$INSTANCE_ID" --region "$REGION" > /dev/null

    echo "  Esperando a estado 'terminated'..."
    while true; do
        STATE=$(aws ec2 describe-instances \
            --instance-ids "$INSTANCE_ID" \
            --query "Reservations[0].Instances[0].State.Name" \
            --output text \
            --region "$REGION")
        [ "$STATE" = "terminated" ] && break
        echo "  Estado: $STATE..."
        sleep 5
    done
    echo "  ✓ Instancia terminada: $INSTANCE_ID"
    ELIMINADOS+=("Instancia: $INSTANCE_ID")
else
    echo "  No se encontró ninguna instancia con ese tag."
fi

# Pequeña pausa para que AWS libere la instancia del Security Group
sleep 5

# ── Eliminar Security Group ───────────────────────────────────────────────────
echo "→ Eliminando Security Group '$SG_NAME'..."
SG_ID=$(aws ec2 describe-security-groups \
    --filters "Name=group-name,Values=$SG_NAME" \
    --query "SecurityGroups[0].GroupId" \
    --output text \
    --region "$REGION" 2>/dev/null || echo "None")

if [ "$SG_ID" != "None" ] && [ -n "$SG_ID" ]; then
    aws ec2 delete-security-group --group-id "$SG_ID" --region "$REGION"
    echo "  ✓ Security Group eliminado: $SG_ID"
    ELIMINADOS+=("Security Group: $SG_ID")
else
    echo "  Security Group no encontrado."
fi

# ── Eliminar Key Pair en AWS ──────────────────────────────────────────────────
echo "→ Eliminando Key Pair '$KEY_NAME' en AWS..."
if aws ec2 delete-key-pair --key-name "$KEY_NAME" --region "$REGION" 2>/dev/null; then
    echo "  ✓ Key Pair eliminado de AWS"
    ELIMINADOS+=("Key Pair AWS: $KEY_NAME")
else
    echo "  Key Pair no encontrado en AWS."
fi

# ── Borrar archivo .pem local ─────────────────────────────────────────────────
if [ -f "$PEM_FILE" ]; then
    rm -f "$PEM_FILE"
    echo "  ✓ Archivo '$PEM_FILE' eliminado"
    ELIMINADOS+=("Archivo local: $PEM_FILE")
fi

# ── Resumen ───────────────────────────────────────────────────────────────────
echo ""
echo "✅ Limpieza completa. Recursos eliminados:"
for item in "${ELIMINADOS[@]}"; do
    echo "   • $item"
done

if [ ${#ELIMINADOS[@]} -eq 0 ]; then
    echo "   (No había recursos que eliminar)"
fi
echo ""

# Meme Finder · AWS Cloud Club

Buscador de memes desplegado en AWS EC2. Demo en vivo para la presentación **"Tu Primer Servidor en la Nube"**.

---

## Demo en 3 comandos

```bash
# Desde la raíz del proyecto:

# 1. Lanzar todo en AWS (~2 minutos)
./deploy/launch_ec2.sh

# 2. Abrir la URL que imprime el script
open http://<IP-pública>

# 3. Al terminar, limpiar todos los recursos
./deploy/cleanup.sh
```

> Si tu cuenta AWS usa SSO o perfiles nombrados, pasa el perfil como variable de entorno:
> ```bash
> AWS_PROFILE=mi-perfil ./deploy/launch_ec2.sh
> ```

---

## Estructura del proyecto

```
├── app.py                  ← Backend Flask (3 endpoints)
├── templates/
│   └── index.html          ← Frontend completo (HTML + CSS + JS inline)
├── requirements.txt        ← flask, gunicorn, requests
├── deploy/
│   ├── setup.sh            ← User-data: configura la instancia al arrancar
│   ├── launch_ec2.sh       ← Lanza la instancia EC2
│   └── cleanup.sh          ← Elimina todos los recursos AWS
└── tests/
    └── test_app.py         ← Tests de los 3 endpoints
```

---

## Requisitos

- Python 3.9+
- AWS CLI instalado y autenticado (`aws configure` o perfil SSO)
- Permisos EC2 en la cuenta AWS

---

## Desarrollo local

```bash
# Instalar dependencias
pip install -r requirements.txt

# Correr en modo desarrollo
python app.py

# Abrir en el navegador
open http://localhost:5000
```

## Tests

```bash
pip install pytest
pytest tests/ -v
```

---

## Cómo funciona

1. **`launch_ec2.sh`** verifica las credenciales AWS, crea el Security Group y Key Pair, obtiene el AMI más reciente de Amazon Linux 2023, y lanza una instancia `t2.micro` con `setup.sh` como user-data.

2. **`setup.sh`** corre automáticamente al arrancar la instancia. Instala Python, Flask, Gunicorn y Nginx en un virtualenv, escribe el código de la app directamente (sin depender de un repositorio externo), y levanta un servicio systemd.

3. **`app.py`** expone tres endpoints:
   - `GET /` → página web
   - `GET /api/memes?q=<query>` → búsqueda con caché de 10 min y fallback a top 12
   - `GET /health` → estado del servicio

4. **`index.html`** hace fetch al backend y muestra los resultados en un grid responsive (sin npm, sin frameworks).

---

## Free Tier

El beneficio depende de cuándo creaste tu cuenta AWS:

| Cuenta creada | Instancia gratis | Duración |
|---|---|---|
| Antes del 15 jul 2025 | `t2.micro` (o `t3.micro` donde no haya t2) | 12 meses |
| Desde el 15 jul 2025 | `t3.micro`, `t3.small`, `t4g.micro`, `t4g.small` | 6 meses |

> Si tu cuenta es posterior a julio 2025, cambia `INSTANCE_TYPE="t2.micro"` por `INSTANCE_TYPE="t3.micro"` en `deploy/launch_ec2.sh` antes de lanzar.

Ejecuta `./deploy/cleanup.sh` al terminar para evitar cargos inesperados.

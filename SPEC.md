# SPEC: Demo en Vivo — Buscador de Memes en AWS
## AWS Cloud Club · "Tu Primer Servidor en la Nube"

> Spec para Claude Code. Implementar una app web de búsqueda de memes
> que se despliega en una instancia EC2 de AWS. El objetivo es usarla
> como demo en vivo durante una presentación de ~8 minutos para
> universitarios en un AWS Cloud Club.
>
> Prioridades: que funcione, que se vea bien, que sea fácil de explicar.

---

## Visión del producto

Un buscador de memes accesible desde el navegador, desplegado en una EC2.
El público escribe un término (ej: "aws", "debugging", "monday") y ve
un grid de memes relevantes obtenidos desde la API pública de Imgflip.
La magia no es el código — es que corre en **su servidor en la nube**.

---

## Stack técnico

| Capa | Tecnología | Razón |
|---|---|---|
| Backend | Python 3.10+ · Flask | Simple, didáctico, sin magia |
| Frontend | HTML + CSS + JS vanilla | Sin frameworks, todo en un archivo |
| API de memes | Imgflip API (pública, sin auth) | Gratis, sin registro, confiable |
| Servidor web | Gunicorn + Nginx como reverse proxy | Setup real, no solo `flask run` |
| Infraestructura | AWS EC2 `t2.micro` · Amazon Linux 2023 | Free Tier, objetivo del demo |
| Deploy | Script bash de user-data | Se configura sola al arrancar |

---

## Estructura de archivos

```
meme-finder/
├── SPEC.md                   ← este archivo
├── README.md
├── requirements.txt          ← flask, gunicorn, requests
├── app.py                    ← servidor Flask principal
├── templates/
│   └── index.html            ← UI completa (HTML + CSS + JS inline)
├── deploy/
│   ├── setup.sh              ← user-data script para EC2
│   ├── launch_ec2.sh         ← script bash para lanzar la instancia
│   └── cleanup.sh            ← script bash para eliminar todo
└── tests/
    └── test_app.py           ← tests básicos de los endpoints
```

---

## Requisitos funcionales

### RF-01 · Backend Flask (`app.py`)

Tres endpoints, nada más:

**`GET /`**
- Sirve el `index.html` principal.

**`GET /api/memes?q=<query>`**
- Recibe un término de búsqueda como query param.
- Llama a `https://api.imgflip.com/get_memes` (endpoint público, sin auth).
- Filtra los memes cuyo `name` contenga el término buscado (case-insensitive).
- Si no hay resultados para el término, devolver los 12 memes más populares
  como fallback.
- Responde con JSON:
  ```json
  {
    "memes": [
      {
        "id": "181913649",
        "name": "Drake Hotline Bling",
        "url": "https://i.imgflip.com/30b1gx.jpg",
        "width": 1200,
        "height": 1200
      }
    ],
    "total": 4,
    "query": "drake",
    "fallback": false
  }
  ```
- Cachear la respuesta de Imgflip en memoria por 10 minutos para no
  hammear la API en cada búsqueda.

**`GET /health`**
- Responde `{"status": "ok", "service": "meme-finder"}` con código 200.
- Usado por el script de deploy para verificar que la app está viva.

### RF-02 · Frontend (`templates/index.html`)

Una sola página, todo inline (sin archivos CSS o JS separados).

**Layout:**
```
┌──────────────────────────────────────────┐
│  🔥 Meme Finder  ·  AWS Cloud Club       │  ← Header naranja AWS
├──────────────────────────────────────────┤
│                                          │
│     [ 🔍 Busca un meme...        ] [Go]  │  ← Search bar centrada
│                                          │
│  Sugerencias: aws  debugging  monday     │  ← Tags clickeables
│                                          │
├──────────────────────────────────────────┤
│  ┌────┐  ┌────┐  ┌────┐  ┌────┐         │
│  │    │  │    │  │    │  │    │         │  ← Grid de memes
│  └────┘  └────┘  └────┘  └────┘         │
│  Drake   Distracted  Buzz  Two Buttons   │
└──────────────────────────────────────────┘
│  🚀 Desplegado en AWS EC2 · t2.micro    │  ← Footer
└──────────────────────────────────────────┘
```

**Comportamiento:**
- Al cargar la página, mostrar automáticamente los memes más populares.
- Al escribir en el input y presionar Enter o el botón, buscar.
- Al hacer click en un tag de sugerencia, buscar ese término.
- Mostrar un spinner mientras carga.
- Si la búsqueda no tiene resultados, mostrar mensaje: `"No encontré memes de '<query>', pero aquí tienes los clásicos 🤷"` y mostrar el fallback.
- Cada meme en el grid debe mostrar su nombre debajo de la imagen.
- Al hacer hover sobre un meme, mostrar su nombre en un tooltip y escalar
  ligeramente la imagen (efecto CSS, sin JS).
- El grid debe ser responsive: 4 columnas en desktop, 2 en tablet, 1 en móvil.

**Estética:**
- Colores AWS: fondo oscuro `#131F35`, naranja `#FF9900`, texto blanco.
- Fuente: system font stack (`-apple-system, BlinkMacSystemFont, 'Segoe UI'`).
- Sin librerías externas de CSS. Todo custom, menos de 150 líneas de CSS.
- Se debe ver bien en Chrome/Firefox/Safari en laptop.

**Tags de búsqueda sugeridos (hardcodeados):**
`aws` · `debugging` · `monday` · `drake` · `success` · `change my mind`

### RF-03 · Script de user-data (`deploy/setup.sh`)

Script bash que corre automáticamente al arrancar la instancia EC2.
Debe hacer todo el setup sin intervención manual:

```bash
#!/bin/bash
# 1. Actualizar sistema
dnf update -y

# 2. Instalar Python, pip, Nginx, git
dnf install -y python3 python3-pip nginx git

# 3. Escribir el código de la app directamente con heredocs
#    (no depender de un repositorio git externo)

# 4. Instalar dependencias Python
pip3 install flask gunicorn requests

# 5. Crear servicio systemd para Gunicorn
#    - La app debe arrancar automáticamente si la instancia se reinicia
#    - Correr en 127.0.0.1:5000

# 6. Configurar Nginx como reverse proxy
#    - Escuchar en puerto 80
#    - Proxy pass a 127.0.0.1:5000

# 7. Iniciar y habilitar ambos servicios
systemctl enable --now meme-finder
systemctl enable --now nginx
```

El script debe escribir logs en `/var/log/meme-finder-setup.log` para
poder debuggear si algo falla (`exec > /var/log/meme-finder-setup.log 2>&1`).

### RF-04 · Script de lanzamiento (`deploy/launch_ec2.sh`)

Script bash que el presentador ejecuta una sola vez para lanzar todo.

```bash
#!/bin/bash
# Uso: ./deploy/launch_ec2.sh
```

Debe:
1. Verificar que `aws` CLI está instalado y autenticado (`aws sts get-caller-identity`).
2. Crear un Security Group `meme-finder-sg` con puertos 22 y 80 abiertos.
   Si ya existe, reutilizarlo.
3. Crear un key pair `meme-finder-key`, guardar el `.pem` y hacer `chmod 400`.
   Si ya existe el archivo `.pem`, preguntar si reutilizar.
4. Obtener el AMI ID más reciente de Amazon Linux 2023 automáticamente.
5. Lanzar la instancia `t2.micro` con el `setup.sh` como user-data.
6. Esperar a que la instancia esté en estado `running` (polling cada 5s).
7. Imprimir la IP pública.
8. Hacer polling a `http://<IP>/health` cada 10s hasta recibir 200 OK
   (máximo 2 minutos de espera).
9. Al confirmar que está up, imprimir en grande:

```
╔══════════════════════════════════════════════╗
║  ✅  MEME FINDER ESTÁ VIVO                   ║
║                                              ║
║  🌐  http://54.123.45.67                     ║
║  🔑  ssh -i meme-finder-key.pem ec2-user@... ║
╚══════════════════════════════════════════════╝
```

### RF-05 · Script de cleanup (`deploy/cleanup.sh`)

```bash
#!/bin/bash
# Uso: ./deploy/cleanup.sh
```

- Pedir confirmación antes de hacer nada: `¿Eliminar todos los recursos? [s/N]`
- Terminar la instancia por tag `Name: meme-finder-instance`.
- Esperar a estado `terminated`.
- Eliminar el Security Group `meme-finder-sg`.
- Eliminar el key pair `meme-finder-key` en AWS.
- Borrar el archivo `meme-finder-key.pem` local.
- Imprimir resumen de lo eliminado.

---

## Requisitos no funcionales

### RNF-01 · Cero dependencias de frontend

Nada de npm, nada de bundlers, nada de React. El `index.html` debe abrirse
directo en el navegador y funcionar. Esto hace que el código sea explicable
línea por línea en 30 segundos frente a estudiantes.

### RNF-02 · Sin credenciales en el código

Las credenciales AWS solo vienen de `aws configure` o variables de entorno.
Ningún archivo del proyecto debe contener Access Keys. El `.gitignore` debe
incluir `*.pem`, `.env`, y `**/__pycache__`.

### RNF-03 · Tolerancia a fallos de red

La app no debe caerse si Imgflip no responde. Si la llamada a la API falla,
responder con un JSON de error amigable y código 503, no lanzar una excepción
no manejada.

### RNF-04 · Arranque rápido del demo

El tiempo entre ejecutar `launch_ec2.sh` y ver la página en el navegador
debe ser menor a **3 minutos** en condiciones normales. El user-data está
diseñado para esto: sin compilaciones, sin builds, solo instalar y arrancar.

### RNF-05 · Free Tier safe

Solo usar `t2.micro`. El script debe imprimir una advertencia si se intenta
cambiar el instance type a algo diferente de `t2.micro`.

### RNF-06 · Código didáctico

- Comentarios en **español**, explicando el *por qué*, no el *qué*.
- Funciones cortas con nombres descriptivos.
- Sin abstracciones innecesarias. Que un estudiante de 2do semestre lo entienda.

---

## `requirements.txt`

```
flask==3.0.3
gunicorn==22.0.0
requests==2.32.3
```

---

## Variables de configuración en `launch_ec2.sh`

```bash
REGION="us-east-1"
INSTANCE_TYPE="t2.micro"
KEY_NAME="meme-finder-key"
SG_NAME="meme-finder-sg"
INSTANCE_TAG="meme-finder-instance"
```

---

## Criterios de aceptación

- [ ] `python app.py` levanta el servidor en `localhost:5000` y la página carga.
- [ ] La búsqueda por "aws" devuelve memes relevantes o el fallback con mensaje.
- [ ] Los tags de sugerencia funcionan al hacer click.
- [ ] `GET /health` responde 200 con JSON válido.
- [ ] `./deploy/launch_ec2.sh` lanza la instancia y confirma que está up sin intervención manual.
- [ ] Al abrir `http://<IP-pública>` en el navegador se ve el buscador funcionando.
- [ ] `./deploy/cleanup.sh` elimina todos los recursos sin dejar nada huérfano.
- [ ] Si se corre `launch_ec2.sh` dos veces sin cleanup, no crashea.
- [ ] La app responde con 503 amigable si Imgflip no está disponible.

---

## Flujo del demo en vivo (guía para el presentador)

```
[0:00] Mostrar la estructura del proyecto en el editor
       → "Aquí está todo. Tres archivos principales. Eso es."

[0:30] Ejecutar ./deploy/launch_ec2.sh
       → "Este script reemplaza todo lo que haríamos a mano en la consola."

[1:00] Mientras espera el arranque (~90s), mostrar app.py
       → "El backend son literalmente 30 líneas. Flask hace el trabajo pesado."

[2:00] Mostrar index.html
       → "El frontend es HTML puro. Sin npm. Sin webpack. Sin drama."

[3:00] El script imprime la URL. Abrir en el navegador.
       → "¿Ven? Está en internet. En SU servidor. En AWS."

[3:30] Buscar "aws" → mostrar resultados
[4:00] Buscar "debugging" → mostrar resultados
       → "Busquemos algo que todos aquí conocemos..."

[5:00] Abrir la consola de AWS, mostrar la instancia corriendo en EC2
       → "Aquí está físicamente. EC2. t2.micro. Free Tier."

[6:00] Conectarse por SSH desde la terminal
       → "Y puedo entrar al servidor como si fuera mi propia máquina."

[7:00] Ejecutar ./deploy/cleanup.sh
       → "Y así de fácil, limpio todo. Cero cargos. Cero drama."

[8:00] ✅ Fin del demo
```

---

## Notas para Claude Code

- Generar todos los archivos de la estructura de una sola vez.
- El `setup.sh` debe embeber el código completo de `app.py` e `index.html`
  directamente usando heredocs de bash. La instancia debe ser autosuficiente
  sin depender de ningún repositorio git externo.
- Si algo puede fallar en un demo en vivo frente a 40 estudiantes, agregar
  un fallback o mensaje de error amigable. El peor momento para ver un stack
  trace de Python es con el proyector encendido.
- El `README.md` debe tener una sección "Demo en 3 comandos" al inicio, antes
  de cualquier explicación larga.

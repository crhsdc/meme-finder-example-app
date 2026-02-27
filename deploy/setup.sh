#!/bin/bash
# setup.sh — User-data script para EC2
# Se ejecuta automáticamente la primera vez que arranca la instancia.
# Todos los logs van a /var/log/meme-finder-setup.log para facilitar debugging.

set -e
exec > /var/log/meme-finder-setup.log 2>&1

echo "=== Meme Finder Setup — $(date) ==="

APP_DIR="/home/ec2-user/meme-finder"

# ── 1. Actualizar el sistema ──────────────────────────────────────────────────
echo "[1/7] Actualizando sistema..."
dnf update -y

# ── 2. Instalar dependencias del sistema ──────────────────────────────────────
echo "[2/7] Instalando Python, Nginx y Git..."
dnf install -y python3 python3-pip nginx git

# ── 3. Crear estructura de directorios ───────────────────────────────────────
echo "[3/7] Creando estructura de archivos..."
mkdir -p "$APP_DIR/templates"

# ── 4a. Escribir app.py ───────────────────────────────────────────────────────
cat > "$APP_DIR/app.py" << 'PYTHON_APP_EOF'
import time
import requests
from flask import Flask, request, jsonify, render_template

app = Flask(__name__)

# Caché simple en memoria — no necesitamos Redis para este demo
_cache = {
    "memes": [],
    "timestamp": 0,
}
CACHE_TTL = 600  # 10 minutos en segundos


def obtener_memes_de_imgflip():
    """
    Obtiene el catálogo completo de memes desde Imgflip.
    Usamos caché para no martillar la API con cada búsqueda.
    """
    ahora = time.time()

    # Si el caché está vigente, devolverlo sin hacer una petición de red
    if _cache["memes"] and (ahora - _cache["timestamp"]) < CACHE_TTL:
        return _cache["memes"]

    try:
        respuesta = requests.get(
            "https://api.imgflip.com/get_memes",
            timeout=5,  # 5 segundos máximo — no queremos colgar el demo
        )
        respuesta.raise_for_status()
        datos = respuesta.json()

        if datos.get("success"):
            _cache["memes"] = datos["data"]["memes"]
            _cache["timestamp"] = ahora
            return _cache["memes"]

    except Exception:
        # Si Imgflip falla pero tenemos caché viejo, mejor usarlo que nada
        if _cache["memes"]:
            return _cache["memes"]
        raise  # Si no hay caché, propagar el error para que el endpoint lo maneje

    return []


@app.route("/")
def index():
    """Sirve la página principal del buscador."""
    return render_template("index.html")


@app.route("/api/memes")
def buscar_memes():
    """
    Endpoint de búsqueda. Filtra memes por nombre.
    Si no hay coincidencias, devuelve los 12 más populares como fallback.
    """
    query = request.args.get("q", "").strip()

    try:
        todos_los_memes = obtener_memes_de_imgflip()
    except Exception as e:
        # No dejamos que un error de red baje el demo
        return jsonify({
            "error": "No se pudo conectar con Imgflip. Intenta de nuevo en unos segundos.",
            "detalle": str(e),
        }), 503

    def normalizar(meme):
        return {
            "id": meme["id"],
            "name": meme["name"],
            "url": meme["url"],
            "width": meme["width"],
            "height": meme["height"],
        }

    if not query:
        # Sin búsqueda, mostrar los 12 más populares del catálogo
        return jsonify({
            "memes": [normalizar(m) for m in todos_los_memes[:12]],
            "total": min(12, len(todos_los_memes)),
            "query": "",
            "fallback": False,
        })

    # Buscar memes cuyo nombre contenga la query (sin importar mayúsculas)
    resultados = [
        normalizar(m)
        for m in todos_los_memes
        if query.lower() in m["name"].lower()
    ]

    # Si no encontramos nada, usar los populares como fallback
    usando_fallback = len(resultados) == 0
    if usando_fallback:
        resultados = [normalizar(m) for m in todos_los_memes[:12]]

    return jsonify({
        "memes": resultados,
        "total": len(resultados),
        "query": query,
        "fallback": usando_fallback,
    })


@app.route("/health")
def health():
    """
    Endpoint de salud. El script de deploy lo usa para saber
    si la app ya está lista para recibir tráfico.
    """
    return jsonify({"status": "ok", "service": "meme-finder"})


if __name__ == "__main__":
    # Solo para desarrollo local. En producción usamos Gunicorn como servidor WSGI.
    app.run(host="0.0.0.0", port=5000, debug=True)
PYTHON_APP_EOF

# ── 4b. Escribir index.html ───────────────────────────────────────────────────
cat > "$APP_DIR/templates/index.html" << 'HTML_INDEX_EOF'
<!DOCTYPE html>
<html lang="es">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Meme Finder · AWS Cloud Club</title>
    <style>
        /* Variables de color — paleta AWS */
        :root {
            --bg: #131F35;
            --orange: #FF9900;
            --white: #FFFFFF;
            --card-bg: #1E2E4A;
            --card-border: #2A3F60;
            --text-muted: #8899BB;
        }

        * { margin: 0; padding: 0; box-sizing: border-box; }

        body {
            background: var(--bg);
            color: var(--white);
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            min-height: 100vh;
            display: flex;
            flex-direction: column;
        }

        /* ── Header ── */
        header {
            background: linear-gradient(135deg, #0F1A2E, #1A2F4A);
            border-bottom: 3px solid var(--orange);
            padding: 20px 32px;
            display: flex;
            align-items: center;
            justify-content: space-between;
        }

        header h1 { font-size: 1.6rem; font-weight: 700; }
        header h1 span { color: var(--orange); }

        .badge {
            background: var(--orange);
            color: #000;
            font-size: 0.75rem;
            font-weight: 700;
            padding: 4px 12px;
            border-radius: 20px;
            letter-spacing: 0.5px;
        }

        /* ── Búsqueda ── */
        .search-section {
            padding: 40px 32px 20px;
            text-align: center;
        }

        .search-box {
            display: flex;
            max-width: 560px;
            margin: 0 auto 16px;
            gap: 8px;
        }

        .search-box input {
            flex: 1;
            padding: 14px 20px;
            border: 2px solid var(--card-border);
            border-radius: 10px;
            background: var(--card-bg);
            color: var(--white);
            font-size: 1rem;
            outline: none;
            transition: border-color 0.2s;
        }

        .search-box input::placeholder { color: var(--text-muted); }
        .search-box input:focus { border-color: var(--orange); }

        .search-box button {
            padding: 14px 24px;
            background: var(--orange);
            color: #000;
            border: none;
            border-radius: 10px;
            font-size: 1rem;
            font-weight: 700;
            cursor: pointer;
            transition: opacity 0.2s, transform 0.1s;
            font-family: inherit;
        }

        .search-box button:hover { opacity: 0.9; transform: translateY(-1px); }
        .search-box button:active { transform: translateY(0); }

        /* ── Tags sugeridos ── */
        .tags {
            display: flex;
            flex-wrap: wrap;
            gap: 8px;
            justify-content: center;
        }

        .tags span { font-size: 0.8rem; color: var(--text-muted); align-self: center; }

        .tag {
            padding: 6px 14px;
            background: transparent;
            border: 1px solid var(--card-border);
            border-radius: 20px;
            color: var(--text-muted);
            cursor: pointer;
            font-size: 0.85rem;
            font-family: inherit;
            transition: all 0.2s;
        }

        .tag:hover {
            border-color: var(--orange);
            color: var(--orange);
            background: rgba(255, 153, 0, 0.08);
        }

        /* ── Info de resultados ── */
        #results-info {
            text-align: center;
            padding: 12px 32px 0;
            font-size: 0.9rem;
            color: var(--text-muted);
            min-height: 32px;
        }

        #results-info.fallback { color: var(--orange); }

        /* ── Grid ── */
        main { flex: 1; padding: 20px 32px; }

        .meme-grid {
            display: grid;
            grid-template-columns: repeat(4, 1fr);
            gap: 16px;
        }

        /* ── Card ── */
        .meme-card {
            background: var(--card-bg);
            border: 1px solid var(--card-border);
            border-radius: 10px;
            overflow: hidden;
            transition: transform 0.2s, border-color 0.2s;
            position: relative;
        }

        .meme-card:hover { transform: scale(1.03); border-color: var(--orange); }

        .meme-card img {
            width: 100%;
            aspect-ratio: 1;
            object-fit: cover;
            display: block;
        }

        .meme-name {
            padding: 8px 10px;
            font-size: 0.8rem;
            color: var(--text-muted);
            white-space: nowrap;
            overflow: hidden;
            text-overflow: ellipsis;
        }

        /* Tooltip con el nombre completo — puro CSS, sin JavaScript */
        .tooltip {
            position: absolute;
            bottom: calc(100% - 36px);
            left: 50%;
            transform: translateX(-50%);
            background: rgba(0, 0, 0, 0.88);
            color: var(--white);
            font-size: 0.8rem;
            padding: 6px 10px;
            border-radius: 6px;
            white-space: nowrap;
            pointer-events: none;
            opacity: 0;
            transition: opacity 0.15s;
            z-index: 10;
        }

        .meme-card:hover .tooltip { opacity: 1; }

        /* ── Spinner ── */
        .loading {
            display: flex;
            justify-content: center;
            padding: 60px;
            grid-column: 1 / -1;
        }

        .spinner {
            width: 44px;
            height: 44px;
            border: 4px solid var(--card-border);
            border-top-color: var(--orange);
            border-radius: 50%;
            animation: spin 0.8s linear infinite;
        }

        @keyframes spin { to { transform: rotate(360deg); } }

        /* ── Estado vacío / error ── */
        .empty {
            grid-column: 1 / -1;
            text-align: center;
            padding: 60px;
            color: var(--text-muted);
            font-size: 1.1rem;
        }

        /* ── Footer ── */
        footer {
            border-top: 1px solid var(--card-border);
            padding: 16px 32px;
            text-align: center;
            font-size: 0.8rem;
            color: var(--text-muted);
        }

        footer a { color: var(--orange); text-decoration: none; }

        /* ── Responsive ── */
        @media (max-width: 900px) {
            .meme-grid { grid-template-columns: repeat(2, 1fr); }
        }

        @media (max-width: 480px) {
            header { flex-direction: column; gap: 8px; text-align: center; }
            main, .search-section, footer { padding-left: 16px; padding-right: 16px; }
            .meme-grid { grid-template-columns: 1fr; }
        }
    </style>
</head>
<body>

<header>
    <h1>🔥 <span>Meme</span> Finder</h1>
    <div class="badge">AWS Cloud Club</div>
</header>

<section class="search-section">
    <div class="search-box">
        <input
            type="text"
            id="search-input"
            placeholder="🔍 Busca un meme..."
            autocomplete="off"
        />
        <button onclick="buscar()">Go</button>
    </div>
    <div class="tags">
        <span>Sugerencias:</span>
        <button class="tag" onclick="buscarTag('drake')">drake</button>
        <button class="tag" onclick="buscarTag('fine')">this is fine</button>
        <button class="tag" onclick="buscarTag('brain')">expanding brain</button>
        <button class="tag" onclick="buscarTag('panik')">panik</button>
        <button class="tag" onclick="buscarTag('success')">success</button>
    </div>
</section>

<div id="results-info"></div>

<main>
    <div class="meme-grid" id="grid">
        <div class="loading"><div class="spinner"></div></div>
    </div>
</main>

<footer>
    🚀 Desplegado en <strong>AWS EC2</strong> · t2.micro · Free Tier &nbsp;|&nbsp;
    Memes cortesía de <a href="https://imgflip.com" target="_blank" rel="noopener">Imgflip</a>
</footer>

<script>
    var grid  = document.getElementById('grid');
    var info  = document.getElementById('results-info');
    var input = document.getElementById('search-input');

    // Al cargar la página, mostrar los memes más populares
    window.addEventListener('load', function() { cargarMemes(''); });

    // Buscar al presionar Enter
    input.addEventListener('keydown', function(e) {
        if (e.key === 'Enter') buscar();
    });

    function buscar() {
        cargarMemes(input.value.trim());
    }

    function buscarTag(termino) {
        input.value = termino;
        cargarMemes(termino);
    }

    function cargarMemes(query) {
        // Mostrar spinner mientras cargamos
        grid.innerHTML = '<div class="loading"><div class="spinner"></div></div>';
        info.textContent = '';
        info.className = '';

        var url = query ? '/api/memes?q=' + encodeURIComponent(query) : '/api/memes';

        fetch(url)
            .then(function(res) {
                if (!res.ok) throw new Error('Error ' + res.status);
                return res.json();
            })
            .then(function(datos) {
                if (datos.error) {
                    mostrarError(datos.error);
                } else {
                    renderizarMemes(datos);
                }
            })
            .catch(function() {
                mostrarError('No se pudieron cargar los memes. Revisa tu conexión.');
            });
    }

    function renderizarMemes(datos) {
        grid.innerHTML = '';

        if (!datos.memes || datos.memes.length === 0) {
            grid.innerHTML = '<div class="empty">No encontré memes 🤷</div>';
            return;
        }

        // Mostrar mensaje de resultados o de fallback
        if (datos.fallback && datos.query) {
            info.textContent = 'No encontré memes de "' + datos.query + '", pero aquí tienes los clásicos 🤷';
            info.className = 'fallback';
        } else if (datos.query) {
            info.textContent = datos.total + ' resultado' + (datos.total !== 1 ? 's' : '') + ' para "' + datos.query + '"';
        } else {
            info.textContent = 'Los memes más populares del momento';
        }

        // Crear una card por cada meme
        datos.memes.forEach(function(meme) {
            var card = document.createElement('div');
            card.className = 'meme-card';
            card.innerHTML =
                '<div class="tooltip">' + escapar(meme.name) + '</div>' +
                '<img src="' + escapar(meme.url) + '" alt="' + escapar(meme.name) + '" loading="lazy" onerror="this.style.display=\'none\'" />' +
                '<div class="meme-name">' + escapar(meme.name) + '</div>';
            grid.appendChild(card);
        });
    }

    function mostrarError(mensaje) {
        grid.innerHTML = '<div class="empty">⚠️ ' + escapar(mensaje) + '</div>';
    }

    // Escapar HTML para prevenir XSS — buena práctica aunque los datos sean de una API de memes
    function escapar(texto) {
        var div = document.createElement('div');
        div.appendChild(document.createTextNode(String(texto)));
        return div.innerHTML;
    }
</script>

</body>
</html>
HTML_INDEX_EOF

# ── 5. Instalar dependencias Python en un virtualenv ─────────────────────────
# Usamos venv para no pisar los paquetes del sistema que Amazon Linux instala con rpm
echo "[4/7] Instalando dependencias Python..."
python3 -m venv /home/ec2-user/venv
/home/ec2-user/venv/bin/pip install --quiet flask==3.0.3 gunicorn==22.0.0 requests==2.32.3

# Dar ownership a ec2-user para que pueda conectarse por SSH y ver los archivos
chown -R ec2-user:ec2-user "$APP_DIR" /home/ec2-user/venv

# ── 6. Crear servicio systemd para Gunicorn ───────────────────────────────────
echo "[5/7] Configurando servicio systemd..."
cat > /etc/systemd/system/meme-finder.service << 'SYSTEMD_EOF'
[Unit]
Description=Meme Finder - Buscador de memes en AWS
After=network.target

[Service]
User=ec2-user
WorkingDirectory=/home/ec2-user/meme-finder
ExecStart=/home/ec2-user/venv/bin/gunicorn -w 2 -b 127.0.0.1:5000 app:app
Restart=always
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SYSTEMD_EOF

# ── 7. Configurar Nginx como reverse proxy ────────────────────────────────────
echo "[6/7] Configurando Nginx..."

# Desactivar la configuración por defecto de Nginx
rm -f /etc/nginx/conf.d/default.conf

cat > /etc/nginx/conf.d/meme-finder.conf << 'NGINX_EOF'
server {
    listen 80;
    server_name _;

    location / {
        proxy_pass         http://127.0.0.1:5000;
        proxy_set_header   Host              $host;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_connect_timeout 10s;
        proxy_read_timeout    30s;
    }
}
NGINX_EOF

# ── 8. Iniciar y habilitar servicios ─────────────────────────────────────────
echo "[7/7] Iniciando servicios..."
systemctl daemon-reload
systemctl enable --now meme-finder
systemctl enable --now nginx

echo "=== Setup completo — $(date) ==="
echo "  App en: http://$(curl -s http://169.254.169.254/latest/meta-data/public-ipv4)"

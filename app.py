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

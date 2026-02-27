import json
import pytest
from unittest.mock import patch
from app import app as flask_app


@pytest.fixture
def client():
    """Cliente de prueba de Flask."""
    flask_app.config["TESTING"] = True
    with flask_app.test_client() as client:
        yield client


# ── Datos falsos para no depender de la API real de Imgflip ──────────────────

MEMES_FALSOS = [
    {"id": "1", "name": "Drake Hotline Bling",  "url": "https://example.com/1.jpg", "width": 1200, "height": 1200},
    {"id": "2", "name": "Distracted Boyfriend",  "url": "https://example.com/2.jpg", "width": 1200, "height": 1200},
    {"id": "3", "name": "Two Buttons",           "url": "https://example.com/3.jpg", "width": 1200, "height": 1200},
    {"id": "4", "name": "Change My Mind",        "url": "https://example.com/4.jpg", "width": 1200, "height": 1200},
]


# ── Tests ─────────────────────────────────────────────────────────────────────

def test_health_responde_200(client):
    """El endpoint /health debe responder 200 con el JSON correcto."""
    res = client.get("/health")
    assert res.status_code == 200
    datos = json.loads(res.data)
    assert datos["status"] == "ok"
    assert datos["service"] == "meme-finder"


def test_index_sirve_html(client):
    """El endpoint / debe servir la página HTML principal."""
    res = client.get("/")
    assert res.status_code == 200
    assert b"Meme Finder" in res.data


@patch("app.obtener_memes_de_imgflip")
def test_api_memes_sin_query_devuelve_populares(mock_obtener, client):
    """Sin query, devuelve los memes más populares sin fallback."""
    mock_obtener.return_value = MEMES_FALSOS
    res = client.get("/api/memes")
    assert res.status_code == 200
    datos = json.loads(res.data)
    assert "memes" in datos
    assert datos["fallback"] is False
    assert datos["query"] == ""


@patch("app.obtener_memes_de_imgflip")
def test_api_memes_busqueda_exitosa(mock_obtener, client):
    """Una búsqueda que encuentra resultados devuelve los memes relevantes."""
    mock_obtener.return_value = MEMES_FALSOS
    res = client.get("/api/memes?q=drake")
    assert res.status_code == 200
    datos = json.loads(res.data)
    assert datos["fallback"] is False
    assert datos["total"] == 1
    assert datos["memes"][0]["name"] == "Drake Hotline Bling"


@patch("app.obtener_memes_de_imgflip")
def test_api_memes_busqueda_sin_resultados_usa_fallback(mock_obtener, client):
    """Si no hay resultados, devuelve los populares con fallback=True."""
    mock_obtener.return_value = MEMES_FALSOS
    res = client.get("/api/memes?q=zzz_no_existe_jamas")
    assert res.status_code == 200
    datos = json.loads(res.data)
    assert datos["fallback"] is True
    assert len(datos["memes"]) > 0


@patch("app.obtener_memes_de_imgflip")
def test_api_memes_busqueda_case_insensitive(mock_obtener, client):
    """La búsqueda no debe distinguir mayúsculas de minúsculas."""
    mock_obtener.return_value = MEMES_FALSOS
    res = client.get("/api/memes?q=DRAKE")
    datos = json.loads(res.data)
    assert datos["total"] == 1
    assert datos["memes"][0]["name"] == "Drake Hotline Bling"


@patch("app.obtener_memes_de_imgflip")
def test_api_memes_503_si_imgflip_falla(mock_obtener, client):
    """Si Imgflip no responde, el endpoint devuelve 503 con mensaje amigable."""
    mock_obtener.side_effect = Exception("Connection timeout")
    res = client.get("/api/memes?q=aws")
    assert res.status_code == 503
    datos = json.loads(res.data)
    assert "error" in datos

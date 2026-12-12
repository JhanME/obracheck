from collections import Counter
from datetime import datetime, timezone

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import Snapshot, Work
from app.services import media
from app.services.media import RawItem, build_terms, score_item
from app.services.work_index import apply_snapshot_to_work, refresh_work_search_fields

PARQUE_NAME = (
    "MEJORAMIENTO, AMPLIACION DE LOS SERVICIOS RECREACIONALES, CULTURALES Y DEPORTIVOS DE LAS INSTALACIONES "
    "DEL PARQUE ZONAL LLOQUE YUPANQUI, DISTRITO DE LOS OLIVOS - LIMA - LIMA"
)
GENERIC_DF = Counter({w: 200 for w in (
    "mejoramiento", "ampliacion", "servicios", "recreacionales", "culturales", "deportivos", "instalaciones",
)})

RELEVANT = RawItem(
    title="Los Olivos: Parque Zonal Lloque Yupanqui sigue cerrado tras dos años de obras",
    url="https://news.example/rpp-1", provider="fake", source_name="RPP Noticias", source_domain="rpp.pe",
    published_at=datetime(2016, 10, 8, tzinfo=timezone.utc),
)
NOISE = RawItem(
    title="'La Bella Luz' volvió con 'Adiós Jamás': artistas invitados y fuegos artificiales",
    url="https://news.example/infobae-1", provider="fake", source_name="Infobae", source_domain="infobae.com",
)
OFFICIAL = RawItem(
    title="Inician obras de remodelación en parque zonal Lloque Yupanqui de Los Olivos",
    url="https://news.example/andina-1", provider="fake", source_name="Andina", source_domain="andina.pe",
)
SOCIAL_STRONG = RawItem(
    title="Parque zonal Lloque Yupanqui en Los Olivos abandonado, denuncian robo de materiales",
    url="https://www.facebook.com/post/1", provider="fake", source_name="Facebook", source_domain="facebook.com",
    snippet="Vecinos reclaman por la obra paralizada.",
)
SOCIAL_WEAK = RawItem(
    title="Qué bonito día en Los Olivos", url="https://www.tiktok.com/@x/video/2", provider="fake",
    source_name="TikTok", source_domain="tiktok.com",
)


class FakeProvider:
    def __init__(self, items=None, error: Exception | None = None):
        self.items = items or []
        self.error = error
        self.calls: list[str] = []

    def search(self, query: str):
        self.calls.append(query)
        if self.error:
            raise self.error
        return list(self.items)


@pytest.fixture(scope="module")
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as c:
        yield c


@pytest.fixture
def settings_on(monkeypatch):
    def apply(**overrides):
        s = Settings(media_search_enabled=True, social_search_enabled=False, brave_api_key="",
                     gemma_api_key="", gemma_simulated=True, **overrides)
        monkeypatch.setattr("app.routers.media.get_settings", lambda: s)
        monkeypatch.setattr("app.services.media.get_settings", lambda: s)
        return s
    return apply


def _make_work(status: str, suffix: str) -> str:
    db = SessionLocal()
    try:
        w = Work(name=PARQUE_NAME, name_normalized="", district="Los Olivos", geo_quality="valid",
                 lat=-11.96, lon=-77.07, cui=f"21809{suffix}", entity="MUNICIPALIDAD METROPOLITANA DE LIMA")
        from app.utils import normalize_text
        w.name_normalized = normalize_text(w.name)
        refresh_work_search_fields(w)
        db.add(w)
        db.flush()
        snap = Snapshot(work_id=w.id, status=status, source_id="src_test", hash=f"h_{suffix}")
        db.add(snap)
        db.flush()
        apply_snapshot_to_work(w, snap)
        db.commit()
        return w.id
    finally:
        db.close()


def test_terms_use_distinctive_words_not_boilerplate():
    work = Work(name=PARQUE_NAME, district="Los Olivos", cui="2180981")
    terms = build_terms(work, GENERIC_DF)
    assert terms.phrases[0] == "lloque yupanqui"
    assert terms.queries[0] == '"lloque yupanqui" Los Olivos'
    assert "recreacionales" not in terms.tokens and "olivos" not in terms.tokens
    assert terms.type_phrase == "parque zonal"


def test_score_separates_relevant_from_noise():
    terms = build_terms(Work(name=PARQUE_NAME, district="Los Olivos"), GENERIC_DF)
    s_rel, matched, strong = score_item(RELEVANT.title, None, terms)
    s_noise, _, _ = score_item(NOISE.title, None, terms)
    assert s_rel >= 7 and strong and "lloque yupanqui" in matched and "los olivos" in matched
    assert s_noise < 4


def test_news_flow_pending_then_done_and_cached(client, settings_on, monkeypatch):
    settings_on()
    news = FakeProvider([RELEVANT, NOISE, OFFICIAL])
    social = FakeProvider([SOCIAL_STRONG])
    monkeypatch.setattr(media, "get_news_provider", lambda: news)
    monkeypatch.setattr(media, "get_social_provider", lambda: social)
    wid = _make_work("en_ejecucion", "01")

    first = client.get(f"/api/v1/works/{wid}/media").json()
    assert first["status"] == "pending" and first["news"] == []

    done = client.get(f"/api/v1/works/{wid}/media").json()
    assert done["status"] == "done"
    titles = [n["title"] for n in done["news"]]
    assert RELEVANT.title in titles and OFFICIAL.title in titles and NOISE.title not in titles
    assert done["news"][0]["relevance"] == "alta"
    assert '"lloque yupanqui" Los Olivos' in done["search_terms"]
    # Obra en ejecución, sin informes: no es caso extremo -> no se consultan redes
    assert done["social"] == [] and done["social_checked"] is False and social.calls == []

    calls = len(news.calls)
    client.get(f"/api/v1/works/{wid}/media")
    assert len(news.calls) == calls  # caché de 24 h


def test_social_only_in_extreme_cases_and_flagged_unverified(client, settings_on, monkeypatch):
    settings_on()
    monkeypatch.setattr(media, "get_news_provider", lambda: FakeProvider([RELEVANT]))
    social = FakeProvider([SOCIAL_STRONG, SOCIAL_WEAK])
    monkeypatch.setattr(media, "get_social_provider", lambda: social)
    wid = _make_work("paralizada", "02")

    client.get(f"/api/v1/works/{wid}/media")
    data = client.get(f"/api/v1/works/{wid}/media").json()
    assert data["social_checked"] is True and "paralizada" in data["social_reason"]
    assert [s["url"] for s in data["social"]] == [SOCIAL_STRONG.url]  # la débil no pasa el umbral
    post = data["social"][0]
    assert post["verified"] is False and post["source_type"] == "red_social"
    assert post["contains_allegations"] is True  # "robo" -> aviso reforzado en la app
    assert data["social_disclaimer"] and "no verificadas" in data["social_disclaimer"].lower()


def test_social_disabled_without_provider(client, settings_on, monkeypatch):
    settings_on()
    monkeypatch.setattr(media, "get_news_provider", lambda: FakeProvider([RELEVANT]))
    monkeypatch.setattr(media, "get_social_provider", lambda: None)
    wid = _make_work("paralizada", "03")
    client.get(f"/api/v1/works/{wid}/media")
    data = client.get(f"/api/v1/works/{wid}/media").json()
    assert data["social"] == [] and data["social_checked"] is False and data["social_disclaimer"] is None


def test_provider_failure_returns_failed_without_inventing(client, settings_on, monkeypatch):
    settings_on()
    monkeypatch.setattr(media, "get_news_provider", lambda: FakeProvider(error=RuntimeError("timeout")))
    monkeypatch.setattr(media, "get_social_provider", lambda: None)
    wid = _make_work("en_ejecucion", "04")
    client.get(f"/api/v1/works/{wid}/media")
    data = client.get(f"/api/v1/works/{wid}/media").json()
    assert data["status"] == "failed" and data["news"] == []


def test_gemma_classification_filters_candidates(client, settings_on, monkeypatch):
    settings_on()
    monkeypatch.setattr(media, "get_news_provider", lambda: FakeProvider([RELEVANT, OFFICIAL]))
    monkeypatch.setattr(media, "get_social_provider", lambda: None)
    monkeypatch.setattr(media, "gemma_filter", lambda work, cands: [i for i, c in enumerate(cands) if c is RELEVANT])
    wid = _make_work("en_ejecucion", "05")
    client.get(f"/api/v1/works/{wid}/media")
    data = client.get(f"/api/v1/works/{wid}/media").json()
    assert data["ai_checked"] is True
    assert [n["title"] for n in data["news"]] == [RELEVANT.title]


def test_disabled_and_not_found(client):
    assert client.get("/api/v1/works/w_noexiste/media").status_code == 404
    wid = _make_work("en_ejecucion", "06")
    assert client.get(f"/api/v1/works/{wid}/media").json()["status"] == "disabled"


def test_place_mentions_without_obra_context_are_excluded():
    from app.services.media import _rank

    terms = build_terms(Work(name="CREACION DEL SERVICIO DE PROTECCION EN EL CEMENTERIO LA BALANZA MADRIGAL", district="Comas"),
                        Counter({"servicio": 300, "proteccion": 100, "creacion": 300}))
    feast = RawItem(title="Historias del Día de todos los Santos en el cementerio La Balanza Madrigal de Comas",
                    url="u1", provider="fake")
    work_news = RawItem(title="Comas: obra en cementerio La Balanza Madrigal sigue paralizada", url="u2", provider="fake")
    kept = [r[0].url for r in _rank([feast, work_news], terms, social=False)]
    assert kept == ["u2"]


def test_place_prefix_synonyms_and_type_conflict():
    from collections import Counter
    from app.models import Work
    from app.services.media import _rank, build_terms, needs_refresh, RawItem
    from app.models import MediaSearch

    w = Work(name="MEJORAMIENTO DEL COMPLEJO DEPORTIVO UBICADO EN EL A.H. SAN GENARO, DISTRITO DE CHORRILLOS",
             district="Chorrillos", cui="2341531")
    df = Counter({"san": 3000, "genaro": 25, "mejoramiento": 4000, "ubicado": 200, "h": 800})
    t = build_terms(w, df)
    assert t.phrases == ["san genaro"] and t.type_groups == {"deporte"}
    assert '"san genaro" estadio' in t.queries

    def item(title):
        return RawItem(title=title, url="https://x.pe/" + str(abs(hash(title))), source_name="X", source_domain="x.pe",
                       published_at=None, snippet=None, provider="test")
    ranked = _rank([
        item("Chorrillos: Estadio de San Genaro lleva 13 años sin concluir"),          # sinónimo + topónimo
        item("Padres denuncian deterioro en colegio de San Genaro en Chorrillos"),    # otra obra (colegio)
        item("Entrega de donación a Casa Hogar de zona San Genaro en Chorrillos"),    # solo comparte el lugar
        item("Atacan bus de la empresa San Genaro en Chorrillos"),                    # sin contexto de obra
    ], t, social=False)
    titles = [r[0].title for r in ranked]
    assert titles == ["Chorrillos: Estadio de San Genaro lleva 13 años sin concluir"]
    assert ranked[0][1] >= 7 and ranked[0][3]  # relevancia alta

    from app.models import utcnow
    from app.services.media import SEARCH_ALGO_VERSION
    ms = MediaSearch(work_id="w", status="done", searched_at=utcnow(), algo_version=SEARCH_ALGO_VERSION, queries=['"complejo deportivo" Chorrillos obra'])
    assert needs_refresh(ms, current_queries=t.queries)
    ms.queries = t.queries
    assert not needs_refresh(ms, current_queries=t.queries)


def test_bing_parse_og_image_and_ssrf_guard(monkeypatch):
    from app.services import media

    rss = b"""<?xml version="1.0"?><rss xmlns:News="https://www.bing.com/news/search?q=x&amp;format=rss"><channel>
    <item><title>Estadio San Genaro de Chorrillos ser&#225; demolido</title>
    <link>http://www.bing.com/news/apiclick.aspx?ref=FexRss&amp;url=https%3a%2f%2frpp.pe%2flima%2fnota-123&amp;c=1</link>
    <description>Obra abandonada en Chorrillos</description><pubDate>Sat, 09 Aug 2025 05:45:00 GMT</pubDate>
    <News:Source>RPP</News:Source></item></channel></rss>"""

    class Resp:
        content = rss
    monkeypatch.setattr(media, "_polite_get", lambda *a, **k: Resp())
    [it] = media.BingNewsProvider().search("x")
    assert it.article_url == "https://rpp.pe/lima/nota-123" and it.url == it.article_url
    assert it.source_name == "RPP" and it.snippet == "Obra abandonada en Chorrillos" and "será" in it.title

    page = '<html><head><meta property="og:image" content="https://f.rpp.io/a.jpg?w=860&amp;q=80"></head>'
    assert media.OG_IMAGE_RE[0].search(page).group(1) == "https://f.rpp.io/a.jpg?w=860&amp;q=80"
    page2 = '<meta content="/img/b.png" name="twitter:image">'
    assert media.OG_IMAGE_RE[1].search(page2).group(1) == "/img/b.png"

    # Nunca leer direcciones internas (SSRF)
    for bad in ("http://127.0.0.1/x", "http://localhost/x", "http://169.254.169.254/latest/meta-data", "file:///etc/passwd",
                "http://10.0.0.5/"):
        assert media.fetch_og_image(bad) is None


def test_collect_merges_google_and_bing_duplicates():
    from app.services.media import RawItem, _collect

    class P:
        name = "fake"

        def search(self, q):
            return [
                RawItem(title="Estadio San Genaro sería demolido por daños", url="https://news.google.com/rss/a1",
                        provider="google_news"),
                RawItem(title="Estadio San Genaro sería demolido por daños - América TV", url="https://americatv.com.pe/n1",
                        article_url="https://americatv.com.pe/n1", snippet="Resumen", provider="bing_news"),
            ]
    [item] = _collect(P(), ["q"])
    assert item.article_url == "https://americatv.com.pe/n1" and item.snippet == "Resumen"


def test_old_algo_version_forces_refresh():
    from app.models import MediaSearch, utcnow
    from app.services.media import SEARCH_ALGO_VERSION, needs_refresh
    ms = MediaSearch(work_id="w", status="done", searched_at=utcnow(), queries=["q"], algo_version=None)
    assert needs_refresh(ms, current_queries=["q"])
    ms.algo_version = SEARCH_ALGO_VERSION
    assert not needs_refresh(ms, current_queries=["q"])

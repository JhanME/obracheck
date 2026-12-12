import io
from pathlib import Path

from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.lib.units import cm
from reportlab.platypus import Image as RLImage
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer

from app.config import get_settings
from app.models import Evidence, Report, Work


def build_report_pdf(report: Report, work: Work, evidences: list[Evidence]) -> bytes:
    settings = get_settings()
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, rightMargin=2 * cm, leftMargin=2 * cm, topMargin=2 * cm, bottomMargin=2 * cm)
    styles = getSampleStyleSheet()
    story = []

    story.append(Paragraph("ObraCheck — Borrador de Reporte Ciudadano", styles["Title"]))
    story.append(Spacer(1, 0.4 * cm))
    story.append(Paragraph(f"<b>Obra:</b> {work.name} (CUI: {work.cui or 'No disponible'})", styles["Normal"]))
    story.append(Paragraph(f"<b>Estado del reporte:</b> {report.status} | <b>ID:</b> {report.id}", styles["Normal"]))
    story.append(Spacer(1, 0.4 * cm))

    labels = [
        ("identification", "1. Identificación de la obra"),
        ("facts", "2. Hechos observados"),
        ("official_information", "3. Información oficial registrada"),
        ("evidence", "4. Evidencias adjuntas"),
        ("analysis", "5. Análisis y limitaciones"),
        ("request", "6. Solicitud"),
        ("destination", "7. Entidad destinataria"),
    ]
    fields = report.fields or {}
    for key, title in labels:
        val = fields.get(key) or "No especificado"
        story.append(Paragraph(f"<b>{title}</b>", styles["Heading3"]))
        story.append(Paragraph(str(val), styles["Normal"]))
        story.append(Spacer(1, 0.25 * cm))

    for ev in evidences:
        img_path = settings.upload_path / ev.photo_key
        if img_path.exists():
            story.append(Spacer(1, 0.3 * cm))
            story.append(Paragraph(f"Evidencia {ev.id} (capturada: {ev.captured_at.strftime('%Y-%m-%d %H:%M UTC')})", styles["Italic"]))
            try:
                story.append(RLImage(str(img_path), width=10 * cm, height=7 * cm, kind="proportional"))
            except Exception:
                pass

    doc.build(story)
    return buf.getvalue()

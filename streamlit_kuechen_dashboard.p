# streamlit_kuechen_dashboard.py
# Streamlit Dashboard: Küchen-Vergleich (Möbelix, Mömax, XXXLutz)
# Features:
# - Upload: Google Trends time series CSV (multiTimeline.csv)
# - Upload: Google Trends regional CSV (geoMap.csv)
# - Visuals: Line chart (Trends), Bar charts (Bundesländer), KPI-Table
# - Export: Updated Excel mit Daten & einfachen KPIs
#
# How to run:
# 1) Create a virtualenv and install requirements:
#    python -m venv .venv
#    source .venv/bin/activate  (Linux/macOS)  OR  .venv\Scripts\activate (Windows)
#    pip install streamlit pandas plotly openpyxl
# 2) Run:
#    streamlit run streamlit_kuechen_dashboard.py
#
# Then open the shown local URL in your browser.

import io
import pandas as pd
import streamlit as st
import plotly.express as px
from datetime import datetime
from openpyxl import Workbook

st.set_page_config(page_title="Küchenanbieter Dashboard", layout="wide")

st.title("Küchenanbieter Dashboard — Möbelix / Mömax / XXXLutz")
st.markdown("Upload der Google Trends CSVs (oder benutze die Beispiel-Daten).\n\n" \
            "**multiTimeline.csv** = Zeitreihe (Datum + Keywords).  \
" \
            "**geoMap.csv** = Regionale Werte (Bundesländer).")

# Sidebar for uploads & settings
with st.sidebar:
    st.header("Daten-Upload")
    timeline_file = st.file_uploader("multiTimeline.csv (Zeitreihe)", type=["csv"] , key="t1")
    geo_file = st.file_uploader("geoMap.csv (Regionen)", type=["csv"], key="g1")
    excel_file = st.file_uploader("Optional: bestehende Excel (z.B. Dashboard)" , type=["xlsx"], key="x1")
    st.markdown("---")
    st.header("Visual-Einstellungen")
    rolling = st.slider("Gleitender Durchschnitt (Tage, 0=aus)", 0, 14, 3)
    normalize = st.checkbox("Relativ normalisieren (0-100)", value=True)
    st.markdown("---")
    st.write("Export")
    make_export = st.button("Erstelle aktualisierte Excel-Datei")

# Helper: parse Google Trends timeline CSV robustly
def parse_timeline(csv_bytes):
    # Google Trends `multiTimeline.csv` often contains a header row like: "date,keyword1,keyword2"
    # and sometimes a second metadata row. We'll read with pandas and attempt to fix.
    try:
        df = pd.read_csv(io.BytesIO(csv_bytes))
    except Exception:
        df = pd.read_csv(io.StringIO(csv_bytes.decode('utf-8')))

    # If first column contains 'Date' or similar
    if df.columns[0].lower().startswith('date') or df.columns[0].lower().startswith('zeit'):
        pass
    else:
        # some exports have an extra first unnamed column; try to drop empty col
        df = df.loc[:, ~df.columns.str.contains('^Unnamed')]

    # Try to parse first column as date
    try:
        df.iloc[:,0] = pd.to_datetime(df.iloc[:,0])
    except Exception:
        # If first row is header-like, drop it then parse
        try:
            df = df.drop(0).reset_index(drop=True)
            df.iloc[:,0] = pd.to_datetime(df.iloc[:,0])
        except Exception:
            st.warning("Konnte Datumsspalte nicht korrekt parsen. Bitte prüfen Sie die CSV." )
    df = df.rename(columns={df.columns[0]: 'date'})
    df = df.set_index('date')
    return df.apply(pd.to_numeric, errors='coerce')

# Helper: parse geo csv
def parse_geo(csv_bytes):
    try:
        gdf = pd.read_csv(io.BytesIO(csv_bytes))
    except Exception:
        gdf = pd.read_csv(io.StringIO(csv_bytes.decode('utf-8')))
    # Typical google trends geo CSV has columns: Location, <term>
    # Normalize column names
    gdf = gdf.rename(columns={gdf.columns[0]: 'region'})
    return gdf

# Load or fallback to dummy data
if timeline_file is not None:
    timeline_df = parse_timeline(timeline_file.read())
else:
    st.info("Keine multiTimeline.csv hochgeladen — benutze Beispiel-Daten.")
    dates = pd.date_range(end=datetime.today(), periods=8, freq='7D')
    timeline_df = pd.DataFrame({
        'Möbelix Küche': [40,45,50,55,53,60,62,65],
        'Mömax Küche': [30,35,38,42,40,45,47,48],
        'Lutz Küche': [50,48,52,54,50,55,58,59]
    }, index=dates)

if geo_file is not None:
    geo_df = parse_geo(geo_file.read())
else:
    st.info("Keine geoMap.csv hochgeladen — benutze Beispiel-Regionen.")
    geo_df = pd.DataFrame({
        'region': ['Wien','Niederösterreich','Oberösterreich','Steiermark','Tirol','Salzburg','Kärnten','Burgenland','Vorarlberg'],
        'Möbelix Küche': [75,78,85,70,60,65,55,58,62],
        'Mömax Küche': [60,70,65,65,55,58,50,52,54],
        'Lutz Küche': [90,82,82,75,68,72,60,65,70]
    })

# Optionally normalize columns to 0-100 per row (if requested)
plot_df = timeline_df.copy()
if normalize:
    # normalize each column by its max to scale 0-100, but more typical: scale across dataset
    plot_df = plot_df.apply(lambda x: 100 * (x - x.min()) / (x.max() - x.min()) if x.max() != x.min() else x)

# Apply rolling average if requested
if rolling > 0:
    plot_df = plot_df.rolling(rolling, min_periods=1).mean()

# Main layout: 2 columns
col1, col2 = st.columns((2,1))

with col1:
    st.subheader("Suchtrend (Zeitverlauf)")
    fig = px.line(plot_df.reset_index(), x='date', y=plot_df.columns, labels={'value': 'Suchinteresse', 'date':'Datum'})
    fig.update_layout(legend_title_text='Anbieter')
    st.plotly_chart(fig, use_container_width=True)

    st.subheader("Regionale Verteilung (Bundesländer)")
    # Melt geo_df for plotting
    geo_melt = geo_df.melt(id_vars=['region'], var_name='Anbieter', value_name='Index')
    bar = px.bar(geo_melt, x='region', y='Index', color='Anbieter', barmode='group', labels={'Index':'Suchinteresse','region':'Bundesland'})
    st.plotly_chart(bar, use_container_width=True)

with col2:
    st.subheader("KPIs & Quick-Insights")
    # Simple KPIs: latest value avg
    latest = timeline_df.iloc[-1]
    st.metric(label="Letzter Wert Möbelix", value=f"{latest.get('Möbelix Küche', 'n/a'):.0f}")
    st.metric(label="Letzter Wert Mömax", value=f"{latest.get('Mömax Küche', 'n/a'):.0f}")
    st.metric(label="Letzter Wert Lutz", value=f"{latest.get('Lutz Küche', 'n/a'):.0f}")

    st.markdown("---")
    st.markdown("**Positive & Negative Punkte (Beispiel)**")
    st.write(":green[**Möbelix**] – günstige Preise, viele Aktionen; :red[Negativ] – einzelne Lieferprobleme")
    st.write(":green[**Mömax**] – modernes Design; :red[Negativ] – teils längere Lieferzeiten")
    st.write(":green[**Lutz**] – hohe Markenbekanntheit; :red[Negativ] – teilweise teurer")

# Export updated Excel with all sheets when requested
if make_export:
    out = io.BytesIO()
    # Build a workbook-like export with pandas ExcelWriter
    with pd.ExcelWriter(out, engine='openpyxl') as writer:
        timeline_df.reset_index().to_excel(writer, sheet_name='Trends', index=False)
        geo_df.to_excel(writer, sheet_name='Regionale Daten', index=False)
        # Simple KPI sheet
        kpi_df = pd.DataFrame({
            'Anbieter': ['Möbelix','Mömax','Lutz'],
            'Letzter Wert': [round(latest.get('Möbelix Küche', 0),1), round(latest.get('Mömax Küche',0),1), round(latest.get('Lutz Küche',0),1)],
            'Kommentar_Pos': ['günstig; viele Aktionen','modernes Design','hohe Markenbekanntheit'],
            'Kommentar_Neg': ['teilweise Lieferprobleme','längere Lieferzeiten','teils teuer']
        })
        kpi_df.to_excel(writer, sheet_name='Anbieter_Vergleich', index=False)
        writer.save()
        out.seek(0)
    st.success("Excel-Datei erstellt.")
    st.download_button(label="Download: aktualisiertes Dashboard (.xlsx)", data=out, file_name="Kuechen_Dashboard_Aktualisiert.xlsx", mime='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')

st.markdown("---")
st.caption("Hinweis: Für bestmögliche regionale Kartenvisualisierungen kann ein Austria-GeoJSON hinzugefügt werden. Ich kann dir das optional zur Verfügung stellen, falls du willst.")

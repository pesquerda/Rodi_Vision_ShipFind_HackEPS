# Rodi Vision

Aplicación Flutter para registrar revisiones de vehículos y consultar los
resultados del backend FastAPI.

## Conectar con el backend

El backend debe ejecutarse por separado. En Android Emulator, la aplicación
usa la dirección configurada para el portátil Linux. Para el emulador, indícala
explícitamente como `http://10.0.2.2:8000`.

```powershell
flutter run --dart-define=INSPECTION_API_BASE_URL=http://10.0.2.2:8000
```

### Android físico en la misma Wi-Fi

El backend actual está configurado por defecto en
`http://172.16.102.2:8000`. Conecta el móvil y el portátil Linux a la misma
Wi-Fi. En el portátil, desde la carpeta donde están `main.py` y `pipeline.py`,
arranca FastAPI escuchando en todas las interfaces:

```bash
source .venv/bin/activate
uvicorn main:app --host 0.0.0.0 --port 8000
```

Si cambia la IP del portátil, ejecuta o compila la app con la nueva dirección:

```powershell
flutter run -d <id-del-movil> --dart-define=INSPECTION_API_BASE_URL=http://<IP-DEL-PORTÁTIL>:8000
flutter build apk --release --dart-define=INSPECTION_API_BASE_URL=http://<IP-DEL-PORTÁTIL>:8000
```

El APK se genera en `build\app\outputs\flutter-apk\app-release.apk`. El portátil
y FastAPI deben permanecer encendidos y accesibles para que el móvil analice
vídeos. No uses `10.0.2.2` en un móvil físico: esa dirección es solo para el
emulador.

También se puede configurar una URL HTTPS de un túnel con el mismo
`--dart-define`. No incluyas la clave de IA en Flutter: `AI_API_KEY`,
`AI_BASE_URL` y `AI_MODEL` pertenecen únicamente al `.env` del backend.
En iOS, usa HTTPS o configura de forma explícita App Transport Security para
permitir HTTP durante el desarrollo.

Desde la pantalla de revisión se puede cargar un informe de prueba de
`/mock/jordi` o `/mock/sergi`. La revisión automática envía el vídeo 360° a
`POST /analizar` como `multipart/form-data` en el campo `video`, con un tiempo
de espera sin límite fijo configurado en Flutter. Para cada rueda envía juntas
las fotos de perfil y dibujo a `POST /nivel2/neumatico` en el campo `fotos`,
con `juntar_fotos=true`. Al completarse correctamente el análisis de ruedas y
carrocería, elimina del almacenamiento local las fotos de las ruedas; si falla
alguna petición, las conserva para poder reintentar. El informe guarda las
lecturas de flanco devueltas por el backend. Las imágenes de desperfectos del
backend se muestran desde sus URLs.

Los informes completados se guardan en el almacenamiento local de la app y
siguen apareciendo en el historial al volver a abrirla. Desinstalar la app puede
borrar esos datos locales.

Android permite HTTP sin cifrar para este entorno de desarrollo. Para publicar
la aplicación, configura un backend HTTPS y revisa la política de tráfico claro.

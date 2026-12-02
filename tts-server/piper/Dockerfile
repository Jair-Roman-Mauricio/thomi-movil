# Voz ligera del profesor: Piper (ONNX, pensado para CPU modesta) con voz masculina latina.
FROM python:3.11-slim
RUN pip install --no-cache-dir "piper-tts[http]==1.3.0"
WORKDIR /voices
RUN python3 -m piper.download_voices --data-dir /voices es_MX-ald-medium
EXPOSE 5000
CMD ["python3", "-m", "piper.http_server", "--host", "0.0.0.0", "--port", "5000", "--data-dir", "/voices", "-m", "es_MX-ald-medium"]

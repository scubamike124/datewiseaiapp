FROM node:24-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl python3 python3-venv \
    && rm -rf /var/lib/apt/lists/*
RUN python3 -m venv /opt/kokoro \
    && /opt/kokoro/bin/pip install --no-cache-dir kokoro-onnx==0.6.1
WORKDIR /app
RUN mkdir -p /app/models /data \
    && base=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0 \
    && curl -fsSL "$base/kokoro-v1.0.int8.onnx" -o models/model.onnx \
    && curl -fsSL "$base/voices-v1.0.bin" -o models/voices.bin \
    && printf '%s\n' \
       '6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb  models/model.onnx' \
       'bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d  models/voices.bin' \
       | sha256sum -c - \
    && chown node:node /data
COPY --chmod=0644 backend/apple_jws.js backend/cost_guard.js backend/kokoro_speech.mjs backend/owner_access.js backend/
COPY --chmod=0644 backend/kokoro/server.mjs backend/kokoro/render.py backend/kokoro/
RUN chmod 0755 /app/backend /app/backend/kokoro
COPY --chmod=0755 backend/kokoro/entrypoint.sh /usr/local/bin/datewise-kokoro-entrypoint
USER root
ENTRYPOINT ["/usr/local/bin/datewise-kokoro-entrypoint"]
ENV KOKORO_MODEL=/app/models/model.onnx KOKORO_VOICES=/app/models/voices.bin \
    KOKORO_PYTHON=/opt/kokoro/bin/python KOKORO_BIND=0.0.0.0 KOKORO_USAGE_DB=/data/speech.sqlite
CMD ["node", "backend/kokoro/server.mjs"]

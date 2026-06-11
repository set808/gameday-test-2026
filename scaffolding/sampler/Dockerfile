FROM python:3.12-slim

WORKDIR /app
COPY sampler.py /app/sampler.py

RUN pip install --no-cache-dir docker==7.1.0 requests==2.32.3

CMD ["python", "-u", "/app/sampler.py"]

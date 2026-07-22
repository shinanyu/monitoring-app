FROM python:3.12-slim

# stress-ng: 부하 테스트용 / gcc 등: psycopg2 빌드 의존성 대비 (binary 패키지 쓰지만 안전하게 포함)
RUN apt-get update && apt-get install -y --no-install-recommends \
    stress-ng \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

EXPOSE 8000

CMD ["python", "app.py"]

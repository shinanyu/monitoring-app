"""
서버 리소스 모니터링 대시보드 (최소 구현)

- 핵심 지표: CPU / 메모리 사용률 (실측, psutil)
- Redis: 최근 지표 캐싱 (실시간 조회용)
- Postgres: 지표 히스토리 + 임계치 초과 이벤트 로그 (영구 저장)
- 부하 테스트: stress-ng 서브프로세스 실행 -> 사용률 급증 -> CloudWatch 알람 트리거 확인용

주의: 앱 자체는 최소 기능만 구현. 이 프로젝트의 핵심은 이 앱을 배포/운영하는
클라우드 인프라(Terraform, CI/CD, ECS, CloudWatch)이며, 앱은 그 위에 얹는 대상(payload)임.
"""

import os
import json
import subprocess
import time
from datetime import datetime

import psutil
import redis
import psycopg2
from flask import Flask, jsonify, render_template

app = Flask(__name__)

REDIS_URL = os.environ.get("REDIS_URL", "redis://localhost:6379")
DATABASE_URL = os.environ.get("DATABASE_URL", "postgresql://user:pass@localhost:5432/monitoring")
CPU_ALERT_THRESHOLD = float(os.environ.get("CPU_ALERT_THRESHOLD", 70))

r = redis.from_url(REDIS_URL, decode_responses=True)


def get_db_conn():
    return psycopg2.connect(DATABASE_URL)


def init_db():
    """테이블 없으면 생성 (최초 1회)"""
    conn = get_db_conn()
    cur = conn.cursor()
    cur.execute(
        """
        CREATE TABLE IF NOT EXISTS metrics_log (
            id SERIAL PRIMARY KEY,
            cpu_percent FLOAT,
            memory_percent FLOAT,
            recorded_at TIMESTAMP DEFAULT NOW()
        );
        """
    )
    cur.execute(
        """
        CREATE TABLE IF NOT EXISTS alert_events (
            id SERIAL PRIMARY KEY,
            cpu_percent FLOAT,
            threshold FLOAT,
            triggered_at TIMESTAMP DEFAULT NOW()
        );
        """
    )
    conn.commit()
    cur.close()
    conn.close()


def collect_metrics():
    """실측 CPU/메모리 사용률 수집"""
    cpu = psutil.cpu_percent(interval=0.5)
    mem = psutil.virtual_memory().percent
    return cpu, mem


def cache_latest(cpu, mem):
    """Redis에 최신 값 캐싱 (프론트에서 빠르게 조회용)"""
    r.set(
        "latest_metrics",
        json.dumps({"cpu": cpu, "memory": mem, "ts": datetime.utcnow().isoformat()}),
        ex=10,  # 10초 TTL, 계속 갱신되므로 실질적으로 상시 최신값 유지
    )


def log_to_db(cpu, mem):
    """Postgres에 히스토리 영구 저장"""
    conn = get_db_conn()
    cur = conn.cursor()
    cur.execute(
        "INSERT INTO metrics_log (cpu_percent, memory_percent) VALUES (%s, %s)",
        (cpu, mem),
    )
    if cpu >= CPU_ALERT_THRESHOLD:
        cur.execute(
            "INSERT INTO alert_events (cpu_percent, threshold) VALUES (%s, %s)",
            (cpu, CPU_ALERT_THRESHOLD),
        )
    conn.commit()
    cur.close()
    conn.close()


@app.route("/")
def index():
    return render_template("index.html", threshold=CPU_ALERT_THRESHOLD)


@app.route("/api/metrics")
def api_metrics():
    """현재 지표 조회 + 캐싱 + DB 로깅"""
    cpu, mem = collect_metrics()
    cache_latest(cpu, mem)
    log_to_db(cpu, mem)
    return jsonify(
        {
            "cpu_percent": cpu,
            "memory_percent": mem,
            "threshold": CPU_ALERT_THRESHOLD,
            "alert": cpu >= CPU_ALERT_THRESHOLD,
        }
    )


@app.route("/api/history")
def api_history():
    """최근 히스토리 조회 (Postgres)"""
    conn = get_db_conn()
    cur = conn.cursor()
    cur.execute(
        "SELECT cpu_percent, memory_percent, recorded_at FROM metrics_log "
        "ORDER BY recorded_at DESC LIMIT 50"
    )
    rows = cur.fetchall()
    cur.close()
    conn.close()
    return jsonify(
        [{"cpu": row[0], "memory": row[1], "ts": row[2].isoformat()} for row in rows]
    )


@app.route("/api/stress/<int:seconds>", methods=["POST"])
def api_stress(seconds):
    """
    부하 테스트 트리거: stress-ng로 CPU를 인위적으로 채움.
    이 상태에서 CloudWatch CPUUtilization 알람이 실제로 트리거되는지 확인하는 용도.
    """
    seconds = max(1, min(seconds, 300))  # 안전장치: 최대 5분
    cpu_count = psutil.cpu_count()
    subprocess.Popen(
        ["stress-ng", "--cpu", str(cpu_count), "--timeout", f"{seconds}s"]
    )
    return jsonify({"status": "started", "duration_sec": seconds, "cpu_workers": cpu_count})


@app.route("/healthz")
def healthz():
    return jsonify({"status": "ok"})


if __name__ == "__main__":
    # DB 준비될 때까지 재시도 (docker-compose 기동 순서 이슈 대비)
    for attempt in range(10):
        try:
            init_db()
            break
        except Exception as e:
            print(f"DB not ready yet ({attempt+1}/10): {e}")
            time.sleep(3)
    app.run(host="0.0.0.0", port=8000, debug=False)

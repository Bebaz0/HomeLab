FROM python:3.14.10-alpine
RUN pip install --no-cache-dir "mcp>=1.20,<2" httpx uvicorn
COPY server.py /app/server.py
CMD ["python", "/app/server.py"]

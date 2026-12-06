FROM python:3.11-slim

RUN apt-get update && apt-get upgrade -y && apt-get install -y pandoc \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /app

# Copy requirements
COPY requirements.txt .

# Install Python dependencies
RUN pip install --no-cache-dir -r requirements.txt \
    && pip uninstall -y setuptools wheel

# Copy application code
COPY app.py .

# Expose port
EXPOSE 5000

# Run with Flask DEV server
#CMD ["python", "app.py"]
# or PROD: gunicorn
CMD ["gunicorn", "-b", "0.0.0.0:5000", "app:app"]

FROM python:3.11-slim

# Install system dependencies (Pandoc + LaTeX for PDF)
RUN apt-get update && apt-get install -y \
    pandoc \
    texlive-latex-base \
    texlive-fonts-recommended \
    texlive-latex-extra \
    texlive-xetex \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /app

# Copy requirements
COPY requirements.txt .

#debug
RUN ls -l
RUN cat requirements.txt

# Install Python dependencies
RUN pip install --no-cache-dir -r requirements.txt

# Copy application code
COPY app.py .

# Expose port
EXPOSE 5000

# Run with Flask DEV server 
#CMD ["python", "app.py"]
# or PROD: gunicorn
CMD ["gunicorn", "-b", "0.0.0.0:5000", "app:app"]

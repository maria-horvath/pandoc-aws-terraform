from flask import Flask, request, send_file, jsonify
import subprocess
import os
import tempfile
from werkzeug.utils import secure_filename
import boto3
from datetime import datetime

app = Flask(__name__)
app.config['MAX_CONTENT_LENGTH'] = 16 * 1024 * 1024  # 16MB max file size

ALLOWED_INPUT_FORMATS = ['md', 'markdown', 'html', 'docx', 'txt']
ALLOWED_OUTPUT_FORMATS = ['html', 'docx', 'md', 'txt']
S3_BUCKET = os.environ.get('S3_BUCKET', 'pandoc-aws-documents-dev')


@app.route('/health', methods=['GET'])
def health():
    """Health check endpoint"""
    return jsonify({'status': 'healthy', 'service': 'pandoc-api'}), 200


@app.route('/convert', methods=['POST'])
def convert():
    """Convert document using Pandoc and save input/output to S3"""

    # Check if file uploaded
    if 'file' not in request.files:
        return jsonify({'error': 'Source file missing'}), 400

    file = request.files['file']
    if file.filename == '':
        return jsonify({'error': 'Empty filename'}), 400

    # Get format parameters
    output_format = request.form.get('output_format', 'html')

    # Validate output format
    if output_format not in ALLOWED_OUTPUT_FORMATS:
        return jsonify({'error': f'Invalid output format. Allowed: {ALLOWED_OUTPUT_FORMATS}'}), 400

    # Secure filename
    filename = secure_filename(file.filename)
    input_ext = filename.rsplit('.', 1)[1].lower() if '.' in filename else 'txt'

    # Validate input format
    if input_ext not in ALLOWED_INPUT_FORMATS:
        return jsonify({'error': f'Invalid input format. Allowed: {ALLOWED_INPUT_FORMATS}'}), 400

    # Create temp files
    with tempfile.NamedTemporaryFile(delete=False, suffix=f'.{input_ext}') as tmp_input:
        file.save(tmp_input.name)
        input_path = tmp_input.name

    output_filename = f"{filename.rsplit('.', 1)[0]}.{output_format}"
    output_path = os.path.join(tempfile.gettempdir(), output_filename)

    try:
        cmd = [
            'pandoc', input_path,
            '-o', output_path,
            '--standalone'
        ]

        subprocess.run(cmd, check=True)

        # --- S3 UPLOAD (input + output) ---
        try:
            s3 = boto3.client('s3')
            timestamp = datetime.now().strftime('%Y-%m-%d_%H-%M-%S')
            s3_prefix = f"conversions/{timestamp}"

            # Forrás fájl feltöltése S3-ba
            s3.upload_file(
                input_path,
                S3_BUCKET,
                f"{s3_prefix}/input/{filename}"
            )

            # Konvertált fájl feltöltése S3-ba
            s3.upload_file(
                output_path,
                S3_BUCKET,
                f"{s3_prefix}/output/{output_filename}"
            )

            print(f"Files saved to S3: s3://{S3_BUCKET}/{s3_prefix}/")

        except Exception as s3_error:
            # S3 hiba nem szakítja meg a konverziót
            print(f"S3 upload failed (non-critical): {str(s3_error)}")

        # --- SEND FILE + SAFE CLEANUP ---
        response = send_file(
            output_path,
            as_attachment=True,
            download_name=output_filename
        )

        @response.call_on_close
        def cleanup():
            if os.path.exists(input_path):
                os.remove(input_path)
            if os.path.exists(output_path):
                os.remove(output_path)

        return response

    except Exception as e:
        return jsonify({'error': f'Conversion failed: {str(e)}'}), 500


@app.route('/files', methods=['GET'])
def list_files():
    """List all conversions stored in S3"""
    try:
        s3 = boto3.client('s3')
        response = s3.list_objects_v2(
            Bucket=S3_BUCKET,
            Prefix='conversions/',
            Delimiter='/'
        )

        conversions = []
        for prefix in response.get('CommonPrefixes', []):
            folder = prefix['Prefix'].replace('conversions/', '').rstrip('/')
            conversions.append(folder)

        return jsonify({
            'bucket': S3_BUCKET,
            'conversions': sorted(conversions, reverse=True)
        }), 200

    except Exception as e:
        return jsonify({'error': f'Failed to list files: {str(e)}'}), 500


@app.route('/', methods=['GET'])
def index():
    """API info endpoint"""
    return jsonify({
        'service': 'Pandoc Document Converter API',
        'version': '1.0',
        'endpoints': {
            '/health': 'GET - Health check',
            '/convert': 'POST - Convert document (multipart/form-data with file)',
            '/files': 'GET - List all conversions stored in S3',
        },
        'supported_input_formats': ALLOWED_INPUT_FORMATS,
        'supported_output_formats': ALLOWED_OUTPUT_FORMATS,
        'usage': 'curl -F "file=@input.md" -F "output_format=html" http://host:5000/convert -o output.html'
    }), 200


if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=False)
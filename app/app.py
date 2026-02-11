from flask import Flask, request, send_file, jsonify
import subprocess
import os
import tempfile
from werkzeug.utils import secure_filename

app = Flask(__name__)
app.config['MAX_CONTENT_LENGTH'] = 16 * 1024 * 1024  # 16MB max file size

ALLOWED_INPUT_FORMATS = ['md', 'markdown', 'html', 'docx', 'txt']
ALLOWED_OUTPUT_FORMATS = ['pdf', 'html', 'docx', 'md', 'txt']

@app.route('/health', methods=['GET'])
def health():
    """Health check endpoint"""
    return jsonify({'status': 'healthy', 'service': 'pandoc-api'}), 200

@app.route('/convert', methods=['POST'])
def convert():
    """Convert document using Pandoc"""
    
    # Check if file uploaded
    if 'file' not in request.files:
        return jsonify({'error': 'Source file missing'}), 400
    
    file = request.files['file']
    if file.filename == '':
        return jsonify({'error': 'Empty filename'}), 400
    
    # Get format parameters
    output_format = request.form.get('output_format', 'pdf')
    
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

        if output_format == "pdf":
            cmd.append('--pdf-engine=xelatex')

        subprocess.run(cmd, check=True)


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

@app.route('/', methods=['GET'])
def index():
    """API info endpoint"""
    return jsonify({
        'service': 'Pandoc Document Converter API',
        'version': '1.0',
        'endpoints': {
            '/health': 'GET - Health check',
            '/convert': 'POST - Convert document (multipart/form-data with file)',
        },
        'supported_input_formats': ALLOWED_INPUT_FORMATS,
        'supported_output_formats': ALLOWED_OUTPUT_FORMATS,
        'usage': 'curl -F "file=@input.md" -F "output_format=pdf" http://host:5000/convert -o output.pdf'
    }), 200

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=False)

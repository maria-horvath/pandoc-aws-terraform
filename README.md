# pandoc-aws-deployment
Pandoc Flask API code, built in local Docker image, pushed to Registry.


## Docker Image

Available at Gitlab Container Registry:
docker pull registry.gitlab.com/mariahw/pandoc-aws-terraform/pandoc-api:1.0


Local tests before pushed to Registry:
curl -X POST \
  -F "file=@test.md" \
  -F "output_format=html" \
  http://localhost:5000/convert \
  -o output.html
  
 curl -X POST \
  -F "file=@test.md" \
  -F "output_format=pdf" \
  http://localhost:5000/convert \
  -o output.pdf

docker stop pandoc-api-test
docker rm pandoc-api-test

rm test.md output.pdf output.html






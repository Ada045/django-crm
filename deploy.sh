#!/usr/bin/env bash
# Runs on the server, next to docker-compose.yml. Usage: deploy.sh IMAGE_TAG
set -euo pipefail

ECR=926337676555.dkr.ecr.eu-west-2.amazonaws.com
export IMAGE_TAG=$1

cd /home/ubuntu/django-crm
[ -f .env ] || { echo "No .env file in $PWD"; exit 1; }

start() {
  docker compose up -d --force-recreate crm
}

healthy() {
  for _ in {1..12}; do
    sleep 5
    if curl -fs -o /dev/null -H "Host: crm.apps.devs.surf" http://127.0.0.1:8000/; then
      return 0
    fi
  done
  return 1
}

aws ecr get-login-password --region eu-west-2 | docker login --username AWS --password-stdin "$ECR"
docker compose pull -q

# Update the database tables. If this fails, the running app is left alone
docker compose run --rm -T crm python manage.py migrate --noinput

OLD=$(docker ps --filter "name=^django_crm$" --format '{{.Image}}')

if start && healthy; then
  echo "Deployed $IMAGE_TAG"
  cp docker-compose.yml docker-compose.good.yml
  docker images "$ECR/django_crm" --format '{{.Repository}}:{{.Tag}}' | grep -vxF "$ECR/django_crm:$IMAGE_TAG" | xargs -r docker rmi || true
  exit 0
fi

echo "Deploy failed. Last logs:"
docker logs --tail 30 django_crm || true

if [ -n "$OLD" ]; then
  echo "Going back to $OLD"
  cp docker-compose.good.yml docker-compose.yml || true
  export IMAGE_TAG=${OLD##*:}
  start
else
  docker compose stop crm || true
fi
exit 1

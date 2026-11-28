#!/bin/bash

set -euxo pipefail

apt update -y

apt install -y nginx

mkdir -p /var/www/backend

cat > /var/www/backend/index.html <<'HTML'
<!DOCTYPE html>
<html lang="en">
<head>
	<meta charset="UTF-8">
	<meta name="viewport" content="width=device-width, initial-scale=1.0">
	<title>NGINX</title>
</head>
<body>
	<h1>Backend is working!</h1>
    <h2>This response came from the EC2 instance in the private subnet.</h2>
</body>
</html>
HTML

cat > /etc/nginx/sites-available/default <<'NGINX'
server {
    listen 8080 default_server;
    listen [::]:8080 default_server;

    server_name _;

    root /var/www/backend;
    index index.html;

    location / {
        try_files $uri $uri/ =404;
    }
}
NGINX

chown -R www-data:www-data /var/www/backend

nginx -t

systemctl enable --now nginx

systemctl restart nginx

FROM nginxinc/nginx-unprivileged:stable-alpine

COPY default.conf /etc/nginx/conf.d/default.conf
COPY landing.conf /etc/nginx/conf.d/landing.conf
COPY web/ /usr/share/nginx/html/

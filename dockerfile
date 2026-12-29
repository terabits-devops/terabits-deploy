FROM nginx:alpine

COPY  FROM nginx

COPY terabits-deploy/frontend /usr/share/nginx/html

EXPOSE 80

CMD ["nginx","-g","daemon off;"]




FROM node:22-alpine AS build
WORKDIR /app
COPY package.json ./
RUN npm install
COPY index.html vite.config.js ./
COPY src ./src
RUN npm run build

FROM python:3.13-alpine
WORKDIR /app
COPY --from=build /app/dist ./dist
COPY server.py ./
EXPOSE 8000
CMD ["python", "server.py"]

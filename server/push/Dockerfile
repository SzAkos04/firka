FROM node:22-alpine
WORKDIR /app
COPY poll.mjs login.mjs ./
# uid 1000: the data/ folder on the server has to belong to it (README.md)
USER node
CMD ["node", "poll.mjs"]

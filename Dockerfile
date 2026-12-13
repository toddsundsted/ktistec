FROM crystallang/crystal:1.22.3-alpine AS builder
RUN apk update && apk upgrade && apk add make sqlite-static yaml-dev musl-dev gc-dev gc-static pcre2-dev pcre2-static gmp-dev gmp-static
WORKDIR /build/
ARG version
RUN git clone --branch ${version:-main} --depth 1 https://github.com/toddsundsted/ktistec .
RUN shards install --production
RUN crystal build src/ktistec/server.cr --static --no-debug --release

FROM --platform=$BUILDPLATFORM node:latest AS nodebuilder
WORKDIR /build
ARG version
RUN git clone --branch ${version:-main} --depth 1 https://github.com/toddsundsted/ktistec .
RUN npm ci
RUN npm run build

FROM alpine:latest AS server
RUN apk --no-cache add tzdata
WORKDIR /app
COPY --from=nodebuilder /build/etc /app/etc
COPY --from=nodebuilder /build/public /app/public
COPY --from=builder /build/server /bin/server
RUN mkdir /db
RUN ln -s /app/public/uploads /uploads
ENV KTISTEC_DB=/db/ktistec.db
CMD ["/bin/server"]
VOLUME /db /uploads
EXPOSE 3000

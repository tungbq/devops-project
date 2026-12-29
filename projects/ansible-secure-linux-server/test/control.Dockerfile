FROM python:3.13-alpine
RUN apk add --no-cache openssh-client sshpass \
 && pip install --no-cache-dir "ansible-core>=2.19,<3" ansible-lint
WORKDIR /project
ENTRYPOINT ["sleep", "infinity"]

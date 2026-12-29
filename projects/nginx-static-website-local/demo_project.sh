docker build -t my-nginx-static-site .

docker run -d -p 8080:80 my-nginx-static-site

# The server needs a moment to start, so try a few times
curl --retry 10 --retry-delay 1 --retry-all-errors -fsS http://localhost:8080

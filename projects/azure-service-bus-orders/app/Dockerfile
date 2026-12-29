FROM python:3.14-slim@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0
WORKDIR /app
COPY requirements.txt ./
# The running app does not need pip, so it does not stay in the image
RUN pip install --no-cache-dir --no-compile -r requirements.txt && pip uninstall -y pip
COPY *.py schema.sql ./
USER 1000
ENV PYTHONUNBUFFERED=1
# One image for every job: shop.py, worker.py, dead_letters.py and setup_database.py
CMD ["python", "shop.py"]

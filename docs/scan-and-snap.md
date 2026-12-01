# Scan and snap

Signed-in seekers can open `/#/seeker/scan` on a phone browser to take a photo or choose an existing JPG, PNG or WebP image. Camera availability depends on the browser and device. Choose a field, job title and experience level, then select Analyse resume. The page shows the existing analysis progress and a compact result. Other pages retain their existing layouts.

After an image analysis is saved, the backend deletes its storage object and marks `resumes.parsed_data.file_removed` as true. The analysis remains in the logbook. Removed photos cannot be opened in the resume viewer. Interrupted or failed cleanup needs manual reconciliation; no background cleanup service is added.

Create a poster image offline from the app's public base address, without a hash, query or credentials:

```sh
cd ai_backend
APP_URL=https://app.example.test python -m app.cli.qr_poster scan-poster.svg
```

The script requires the system `libqrencode` library. It writes an SVG image with a four-module quiet zone and links to the scan page. Guests first pass through the existing login flow. Print the SVG at a readable size with its white border intact. Replace the example address with the deployed app address before printing.

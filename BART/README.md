# BART notebook summarization

Start the service from the project root with `.\BART\run.ps1`. Keep the PC awake and connect the PC and Android device to the same tailnet. BART runs on CPU, using the English dialogue checkpoint `philschmid/bart-large-cnn-samsum` in `models/`.

On the phone open a notebook, tap **Ask AI**, select transcripts and/or text extracted from images, and tap **Generate Notes**. **Add notes to page** saves the result as a notebook text box. Old OCR text boxes are listed as page text because they were stored without source metadata.

For a fresh PC installation create the environment from this directory with `py -3.12 -m venv .venv`, then run `.\.venv\Scripts\python.exe -m pip install -r requirements.txt`. The first summary downloads the model. Reuse the Whisper backend configuration and deploy the project's transcription-session function. Configure Tailscale Serve with `tailscale serve --bg --set-path=/bart http://127.0.0.1:8001`. The server reads the ticket signing key from the environment or the sibling whisper/.env. The phone receives an HTTPS URL and a short-lived BART ticket after sign-in.

For local browser use, open the private link printed by run.ps1. The API accepts POST /summarize with a bearer ticket and JSON containing a transcript string (120,000 characters maximum).

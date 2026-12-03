---
name: sign
description: "Sign a PDF or Word document with the user's handwritten signature, or enroll a new signature from a photo (crop, clean, GPG-encrypt). Use when the user says 'sign this', 'sign <document>', 'put my signature on', or gives a photo of their signature to set up. Not a certificate-backed digital signature; for DocuSign requests, the user signs inside DocuSign."
---

# sign

`sign-enroll` turns a photo into `${XDG_DATA_HOME:-~/.local/share}/signature/signature.png.gpg`;
`sign` stamps it onto a document next to anchor text. Both print usage when run
without arguments. Never write a decrypted copy of the signature anywhere, and
never send it or a signed document anywhere unasked.

## Enroll from a photo

1. `sign-enroll --preview PHOTO` prints the upright size and writes
   `$XDG_RUNTIME_DIR/signature-preview.png`. View it.
2. If anything besides the signature is in frame, choose a crop `WxH+X+Y` in
   those upright full-resolution pixels (scale up if you measured on a
   downscaled view), rerun `--preview PHOTO CROP`, and repeat until the ink is
   solid, the background clean, and no stroke is clipped.
3. Show the user the preview; on their OK run `sign-enroll PHOTO CROP`
   (`--force` only if they agreed to replace an existing signature).
4. Ask before shredding the source photo; it may be their only copy.

## Sign a document

1. Read the document (`pdftotext FILE -`) and pick the anchor: `sign FILE "By:"`
   puts the signature right of a label; `sign FILE "Jane Doe" above` puts it over
   a printed name. Multi-word anchors match in order; add MATCH# for a repeat.
   Anchors match whole words exactly, and PDFs often hold curly quotes (’), so
   prefer a word without apostrophes.
2. Warn the user a GPG passphrase prompt is coming, then run it. Output is
   `FILE-signed.pdf` (plus `FILE-signed.docx` for a .docx input — check its render too); FILE is never modified.
3. Render the signed page into `$XDG_RUNTIME_DIR`, look at it, delete the
   render, and only then say it is done. Retry with another anchor, mode or
   width if the stamp collides with text. Rotated or scanned pages can misplace
   it; this check is what catches that.

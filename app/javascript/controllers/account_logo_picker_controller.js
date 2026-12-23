import { Controller } from "@hotwired/stimulus";

// Previews the icon chosen in the account form. Nothing is saved until the
// form is submitted: a picked or removed icon travels in a hidden field, an
// upload in the file field.
export default class extends Controller {
  static targets = [
    "preview",
    "image",
    "caption",
    "choice",
    "file",
    "fallback",
    "blank",
  ];
  static values = { pending: String, removal: String };

  disconnect() {
    this.revokePreview();
  }

  previewTargetConnected() {
    this.savedImage = [...this.imageTarget.childNodes].map((node) =>
      node.cloneNode(true),
    );
    this.savedCaption = this.captionTarget.textContent;
    this.choiceTarget.value = "";
    this.showFile();
  }

  // Removing brings back the automatic icon, so that is what the preview shows.
  remove() {
    this.clearFile();
    this.restore();
    this.choiceTarget.value = "remove";
    this.imageTarget.replaceChildren(
      this.fallbackTarget.content.cloneNode(true),
    );
    this.captionTarget.textContent = this.removalValue;
  }

  showFile() {
    const file = this.hasFileTarget && this.fileTarget.files[0];
    if (!file) return;

    this.choiceTarget.value = "";
    this.revokePreview();
    this.previewUrl = URL.createObjectURL(file);
    this.showImage(this.previewUrl, `${file.name} · ${this.pendingValue}`);
  }

  // The image comes from the server-rendered blank, so it keeps the shape of
  // every other account logo and falls back to the initials like one.
  // Without a source (the option's image failed to load and removed itself)
  // the preview shows the initials, as the option does.
  showImage(src, caption) {
    const logo = this.blankTarget.content.cloneNode(true);
    const image = logo.querySelector("img");
    if (src) image.src = src;
    else image.remove();
    this.imageTarget.replaceChildren(logo);
    this.captionTarget.textContent = caption;
  }

  restore() {
    this.choiceTarget.value = "";
    this.imageTarget.replaceChildren(
      ...this.savedImage.map((node) => node.cloneNode(true)),
    );
    this.captionTarget.textContent = this.savedCaption;
  }

  clearFile() {
    if (this.hasFileTarget) this.fileTarget.value = "";
    this.revokePreview();
  }

  revokePreview() {
    if (!this.previewUrl) return;

    URL.revokeObjectURL(this.previewUrl);
    this.previewUrl = null;
  }
}

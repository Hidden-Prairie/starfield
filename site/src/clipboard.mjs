export function copy(text, onResult) {
  if (!navigator.clipboard?.writeText) {
    onResult(false);
    return;
  }

  navigator.clipboard.writeText(text).then(
    () => onResult(true),
    () => onResult(false),
  );
}

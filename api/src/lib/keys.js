/** S3 anahtar duzeni: uploads/<userId>/<photoId>.<ext> (Lambda ayni duzeni bekler). */
export function originalKeyFor(userId, photoId, ext) {
  return `uploads/${userId}/${photoId}.${ext}`;
}

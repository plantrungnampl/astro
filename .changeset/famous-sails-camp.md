---
'astro': patch
---

Fixes a static build that deleted an image imported in a client script or island when another image with the same file name and identical content was only used with `<Image />` or `getImage()`

#!/bin/sh
# Copies the pinned libraries from node_modules into the package's Resources folder.
set -eu
cd "$(dirname "$0")"
out=../Sources/MarkdownRenderKit/Resources
# This build doesn't name its own version, which VendorTests checks, so add it.
{
  node -p '"/*! markdown-it " + require("./node_modules/markdown-it/package.json").version + " https://github.com/markdown-it/markdown-it @license MIT */"'
  cat node_modules/markdown-it/dist/browser/markdown-it.umd.min.js
} > "$out/markdown-it.min.js"
cp node_modules/@highlightjs/cdn-assets/highlight.min.js "$out/"
cp node_modules/dompurify/dist/purify.min.js "$out/"
cp node_modules/katex/dist/katex.min.js "$out/"
cp node_modules/katex/dist/fonts/* "$out/"
# Resources is one flat folder, so the stylesheet names its fonts without "fonts/".
sed 's#url(fonts/#url(#g' node_modules/katex/dist/katex.min.css > "$out/katex.min.css"

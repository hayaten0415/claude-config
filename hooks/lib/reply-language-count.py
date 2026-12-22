# reply-language-check.sh から呼ぶ。標準入力の返事の本文で、かな・漢字の文字数と英字の文字数を「数 数」で出す。
import re
import sys

text = sys.stdin.read()
if not text.strip():
    sys.exit(0)
# コード・URL・パスの英字は、日本語の返事にも入るので数えない。
body = re.sub(r"```.*?```", " ", text, flags=re.S)
body = re.sub(r"`[^`\n]*`", " ", body)
body = re.sub(r"https?://\S+", " ", body)
body = re.sub(r"[\w.-]*/[\w./-]+", " ", body)
japanese = len(re.findall(r"[぀-ヿ一-鿿]", body))
latin = len(re.findall(r"[A-Za-z]", body))
print(japanese, latin)

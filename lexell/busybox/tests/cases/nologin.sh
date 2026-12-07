## nologin refuses [timeout=20]
bb nologin; echo "rc=$?"
## nologin ignores arguments [timeout=20]
bb nologin a b -x; echo "rc=$?"
## nologin --help
bb nologin --help; echo "rc=$?"

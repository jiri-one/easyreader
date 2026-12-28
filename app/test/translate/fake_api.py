#!/usr/bin/env python3
import json
import os
import sys

pending = {}
translations = []


def send(id, **data):
    print(json.dumps(dict(id=id, **data), ensure_ascii=False), flush=True)


for line in sys.stdin:
    call = json.loads(line)
    i, method, params = call["id"], call["method"], call["params"]
    text = params.get("text")
    if text == "die" or (text == "retry" and i == 1):
        break
    if method == "status":
        send(i, result=dict(api=1, version=str(os.getpid()), translation={"en-cs": True}))
    elif method == "lookup":
        if text == "silent":
            continue
        if text == "translations":
            text = ",".join(translations)
        assert params["locale"] in ("cs", "en")
        send(i, result={
            "text": text, "from": params.get("from", "en"), "to": "cs",
            "baseForms": ["whisper"], "groups": [{"headword": "whisper", "entries": [
                {"text": "šeptat", "labels": ["sloveso"], "note": "tiše"}
            ]}], "unknown": True
        })
    elif method == "translate":
        translations.append(text)
        if text == "wait" or (text == "crash" and i == 1):
            pending[params["request"]] = i
        elif text == "missing":
            send(i, error=dict(code="model_missing", message="no model"))
        else:
            send(i, result={"text": "Překlad\n" + text})
    elif method == "cancel":
        if "crash" in translations:
            break
        previous = pending.pop(params["request"], None)
        if previous is not None:
            send(previous, error=dict(code="cancelled"))
        send(i, result={})

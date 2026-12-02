# dist —— 构建产物

`python build_zip.py` 打出来的模块 zip 放在这里，文件名格式：

```
bypass-charger-<module.prop 里的 version>.zip
```

zip **不入版本库**（`.gitignore` 里有 `dist/*.zip`），任何一版都能用
`git checkout <tag> && python build_zip.py` 重新生成。发布版以 GitHub Release 上的附件为准，
安装前可核对其 SHA-256。

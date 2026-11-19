# dist —— 构建产物

`python build_zip.py` 打出来的模块 zip 都放在这里，文件名格式：

```
bypass-charger-<module.prop 里的 version>.zip
```

这些 zip **不入版本库**（`.gitignore` 里有 `dist/*.zip`），因为任何一版都能用
`git checkout <tag> && python build_zip.py` 重新生成；正式发布的包在 GitHub Releases。

本地测试包与正式包的区别只看 `module.prop` 的 `version` 字段：

| 文件名 | version | 用途 |
|---|---|---|
| `bypass-charger-vX.Y.Z.zip` | `vX.Y.Z` | 正常构建，和正式发布的一致 |
| `bypass-charger-vX.Y.Z-test.zip` | `vX.Y.Z-test` | 真机测试用，版本名带 `-test` 便于在设备上区分，`versionCode` 保持与正式版相同（避免以后被当成降级） |

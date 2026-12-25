# Korean-Selca-app

韓国風の色づくりができる、iPhone 向けのセルカ(自撮り)カメラアプリです。SwiftUI で書いています。
アプリ名の「セルカ」は仮の名前です。

## できること

- **カメラ**: フィルターとエフェクトをかけた映像を見ながら撮影。静音撮影、フラッシュ、前後の切り替え、比率(3:4 / 1:1 / 9:16)、ピンチでのズーム、タップでのピント合わせ
- **フィルター 12 種**: mallow / ichigo / snow / custard / apricot / seoul / linen / mocha / sage / lilac / digi / mono。強さは 0〜100
- **エフェクト 4 種**: ふんわり、にじみ、粒子、明るさ
- **アルバム編集**: 撮った写真や手持ちの写真を加工。元の写真は残し、新しい写真として保存
- **前回の設定を復元**: 最後に使ったフィルター、強さ、エフェクト、比率、静音、カメラの向きを次の起動時に引き継ぎ

写真は端末の中だけで処理し、外部には送信しません。

## 動かし方

必要なもの: Xcode 16 以降、iOS 17 以降の iPhone またはシミュレータ

1. `Selca.xcodeproj` を開く
2. 実機で動かすときは、Selca ターゲットの Signing & Capabilities で自分の Team を選ぶ
3. 実行する

シミュレータにはカメラがないので、描いた絵が映像の代わりに流れます。カメラの確認には実機を使ってください。

## 構成

| 場所 | 内容 |
|---|---|
| `Packages/SelcaEngine` | フィルターの定義と色の計算。画面に依存しない |
| `Selca/Rendering` | Core Image と Metal での描画 |
| `Selca/Camera` | 撮影 |
| `Selca/Album` | 写真ライブラリの読み書き |
| `Selca/Editor` | 写真の編集 |

### フィルターを足す

`Packages/SelcaEngine/Sources/SelcaEngine/PhotoFilter.swift` の `all` に 1 件加えると、一覧にも保存にも反映されます。

### テスト

```bash
swift test --package-path Packages/SelcaEngine
```

描画と画面のテストは、Xcode で Product > Test を実行します。

### 静音撮影の画質

静音撮影は映像の 1 コマを保存するので、およそ 1440 × 1920 画素です。静音を切ると約 1200 万画素で撮れますが、iPhone のシャッター音が鳴ります。

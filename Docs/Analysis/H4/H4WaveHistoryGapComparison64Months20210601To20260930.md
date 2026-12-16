# H4共通64か月：欠測影響の追加除外比較

確認日：2026-12-11

## 結果

2021.06.01 00:00以上〜2026.10.01 00:00未満（MT5サーバー時刻）で、既存の`NONE`を残し、`gap_filter=EXCLUDE`を別集計として保存した。全期間追跡・初回完了・形状の分類は共通で、変更するのは欠測影響を追加除外する条件だけ。

親波と副次波の連続完了標本は、元の採用ルールですでに欠測影響を除外しているため、件数・統計とも変更なし。副次波の形状標本だけに差が出た。形状と連続完了は合算しない。

## 副次波・形状の全体比較

表は「追加除外前→追加除外後」。通常pipsで、表示は小数第1位に四捨五入。異なる通貨ペアのpipsを同一金額として混合しない。

| ペア | 件数 | 追加除外 | 中央値（P50） | P75 | P90 |
|---|---:|---:|---:|---:|---:|
| USDJPY | 113→104 | 9件（8.0％） | 294.5→294.4 | 457.1→448.2 | 580.4→588.9 |
| EURUSD | 115→102 | 13件（11.3％） | 175.9→180.3 | 244.0→244.1 | 286.1→274.2 |
| GBPJPY | 138→107 | 31件（22.5％） | 375.7→344.9 | 546.0→503.5 | 774.4→665.7 |

## 波番号別の形状標本

| ペア | 副次波 | 件数 | 中央値（P50） | P75 | P90 |
|---|---|---:|---:|---:|---:|
| USDJPY | i | 52→48 | 299.6→292.1 | 398.6→387.0 | 503.6→480.8 |
| USDJPY | iii | 39→36 | 336.4→336.8 | 556.9→553.1 | 638.6→652.3 |
| USDJPY | v | 10→10 | 315.2→315.2 | 473.2→473.2 | 597.3→597.3 |
| USDJPY | ラベル変更 | 12→10 | 179.7→179.8 | 270.0→363.7 | 426.0→436.0 |
| EURUSD | i | 65→58 | 170.7→175.1 | 222.8→232.1 | 259.8→262.2 |
| EURUSD | iii | 39→35 | 224.4→219.9 | 257.4→251.9 | 349.4→333.4 |
| EURUSD | v | 5→3 | 164.9→164.9 | 186.4→355.6 | 402.3→470.0 |
| EURUSD | ラベル変更 | 6→6 | 145.5→145.5 | 224.7→224.7 | 254.3→254.3 |
| GBPJPY | i | 80→59 | 338.4→334.0 | 500.7→453.7 | 699.0→592.0 |
| GBPJPY | iii | 42→34 | 416.4→371.9 | 621.5→610.8 | 893.0→836.5 |
| GBPJPY | v | 8→7 | 341.9→342.8 | 432.1→447.9 | 617.0→662.8 |
| GBPJPY | ラベル変更 | 8→7 | 434.1→419.3 | 520.4→533.2 | 574.0→579.0 |

## 親波・連続完了標本

下記は追加除外前後で同一。波番号別を含む全統計も一致した。0件の統計値はNULLを保持する。

| ペア | 種別 | 件数 | 中央値（P50） | P75 | P90 |
|---|---|---:|---:|---:|---:|
| USDJPY | 親波 | 90 | 335.8 | 534.8 | 684.7 |
| USDJPY | 副次波・連続完了 | 33 | 337.1 | 534.2 | 629.2 |
| EURUSD | 親波 | 85 | 191.5 | 279.7 | 395.2 |
| EURUSD | 副次波・連続完了 | 35 | 224.4 | 258.9 | 357.9 |
| GBPJPY | 親波 | 78 | 377.8 | 550.6 | 967.4 |
| GBPJPY | 副次波・連続完了 | 26 | 418.3 | 626.4 | 981.6 |

## 除外された形状標本の偏り

終点年で分類。2021年は6〜12月、2026年は1〜9月。欠測が発生した年による分類ではない。

| ペア | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 | 合計 |
|---|---:|---:|---:|---:|---:|---:|---:|
| USDJPY | 2 | 2 | 1 | 2 | 0 | 2 | 9 |
| EURUSD | 2 | 5 | 3 | 1 | 0 | 2 | 13 |
| GBPJPY | 2 | 3 | 7 | 10 | 8 | 1 | 31 |

## 読み取り

- **GBPJPYへの影響が大きい。** 138件中31件（22.5％）を追加除外し、中央値は30.75 pips、P90は108.66 pips低下した。除外31件のうちiが21件、iiiが8件。終点年では2024年10件・2025年8件が多い。
- **USDJPYの全体中央値はほぼ同じ。** 294.5→294.35 pips。P75は下がる一方、P90は580.4→588.88 pipsへ上がった。除外による百分位の変化は一律ではない。
- **EURUSDは中央値が上がり、P90が下がった。** 175.9→180.3 pips、286.14→274.19 pips。vは5件から3件へ減り、P90は402.34→470.02 pipsへ上がる。少数標本の百分位は残った形状の構成に左右される。
- 今回の除外は、波動の起点〜初回完了確認までに記録された欠測が交差するかで決まる。値幅の大小で除外したものではなく、除外対象の価格が誤っていると判定した結果でもない。
- 条件比較では、同じ64か月・同じ欠測フィルター同士を比較する。既存のNONEを参考系列として保持し、EXCLUDEを欠測影響を抑えた比較系列として識別できるようにした。パネル・メールの既定値は変更していない。

## 保存先と集計ID

DBは`output/elliot-frame-wave-history/<SYMBOL>/elliot-frame-wave-history.sqlite`。集計IDは各ペアDB内の値。

| ペア | 追跡Run | EXCLUDE親波 | EXCLUDE形状 | EXCLUDE連続完了 |
|---|---:|---:|---:|---:|
| USDJPY | 3 | 10 | 11 | 12 |
| EURUSD | 1 | 7 | 8 | 9 |
| GBPJPY | 1 | 7 | 8 | 9 |

```powershell
python -X utf8 -B Scripts/Mstng/Analysis/WaveHistory/aggregate_elliot_frame_wave_history.py --database output/elliot-frame-wave-history/USDJPY/elliot-frame-wave-history.sqlite --run-id 3 --start 2021-06-01 --end-exclusive 2026-10-01 --gap-filter EXCLUDE --report output/elliot-frame-wave-history/USDJPY/recheck-64months-EXCLUDE.json
```

再実行のレポートは未作成ファイルを指定する。同じ条件・実装は既存集計を検証して再利用する。

## 検証と実行記録

- 元の69か月集計・追跡情報の内容ハッシュを維持した。既存64か月NONEについても、集計・明細・形状関連・統計を実行前後で比較し、内容ハッシュが一致した。
- 追加除外の採否を、欠測の上下限と包含フラグから別処理で計算して照合した。NONEで採用された標本のうち、欠測交差があるものだけがEXCLUDEで不採用となった。
- 元の除外理由を残し、欠測影響ありに`GAP_EXPOSED_AGGREGATION_FILTER`が追加されることを確認した。値幅・分類・親番号・初回完了等の他の内容は一致した。
- 採用価格から中央値・P75・P90を独立再計算し、年別件数の合計も一致した。
- EXCLUDEの再実行は3ペアとも既存IDを再利用し、DBファイルのSHA-256が変わらなかった。
- 今回は前工程で19テストを通過したコードを変更せず実行した。テストの再実行・元価格DBの再分析は行っていない。追加集計の検証区分はINTERNAL、参照する追跡RunはSOURCE_REPLAY済み。

| ペア | EXCLUDE追加時間 | DB増加量 |
|---|---:|---:|
| USDJPY | 0.204秒 | 2,678,784 bytes |
| EURUSD | 0.162秒 | 2,129,920 bytes |
| GBPJPY | 0.183秒 | 2,416,640 bytes |

追加時間は集計・保存・内部照合の計測値。別途行った比較・DBファイルハッシュ検査の時間を含まない。除外された各形状のキー・波番号・親番号・値幅・時刻・欠測区間は比較JSONの`removed_samples`へ保存した。

- USDJPY：[実行前のNONEハッシュ](../../../output/elliot-frame-wave-history/USDJPY/before-64months-EXCLUDE.json)／[EXCLUDE保存結果](../../../output/elliot-frame-wave-history/USDJPY/aggregation-64months-EXCLUDE.json)／[比較・除外明細・検証](../../../output/elliot-frame-wave-history/USDJPY/comparison-64months-gap-filter.json)
- EURUSD：[実行前のNONEハッシュ](../../../output/elliot-frame-wave-history/EURUSD/before-64months-EXCLUDE.json)／[EXCLUDE保存結果](../../../output/elliot-frame-wave-history/EURUSD/aggregation-64months-EXCLUDE.json)／[比較・除外明細・検証](../../../output/elliot-frame-wave-history/EURUSD/comparison-64months-gap-filter.json)
- GBPJPY：[実行前のNONEハッシュ](../../../output/elliot-frame-wave-history/GBPJPY/before-64months-EXCLUDE.json)／[EXCLUDE保存結果](../../../output/elliot-frame-wave-history/GBPJPY/aggregation-64months-EXCLUDE.json)／[比較・除外明細・検証](../../../output/elliot-frame-wave-history/GBPJPY/comparison-64months-gap-filter.json)

[段階別の進捗・所要時間の記録](H4WaveHistoryImportProgress20261211.md)を実装・検証し、[残り25ペアの正式DB登録](H4WaveHistoryStorage25Pairs20261211.md)も完了した。次は全28ペアの集計結果を比較する。

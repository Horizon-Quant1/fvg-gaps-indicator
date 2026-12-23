# FVG Gaps indicator

Draws fair value gaps on gold (XAUUSD, 15-minute) and shows how far each one has proved itself, with exact prices. It only draws. It never places a trade.

| Platform | File | Version |
|---|---|---|
| TradingView | `tradingview/FVG_Gaps.pine` | 1.33 |
| MetaTrader 5 | `mt5/FVG_Gaps.mq5` | 1.32 |

The rules are the same on both platforms. Every term is defined with a picture in [docs/DEFINITIONS.md](docs/DEFINITIONS.md).

## Setup on TradingView

1. Open **XAUUSD** on a **15-minute** chart.
2. Open the **Pine Editor**.
3. Clear the editor completely, then paste in the whole of `tradingview/FVG_Gaps.pine`.
4. Click **Save**, then **Add to chart**.
5. When TradingView asks for a point, click on a gap. The nearest one is selected.
6. Save the chart layout to keep your colours and settings.

If the editor says a name is already defined, the old code is still there. Clear it and paste again.

## Setup on MetaTrader 5

1. Open **File > Open Data Folder**, then **MQL5 > Indicators**.
2. Copy `mt5/FVG_Gaps.mq5` into that folder.
3. Open it in MetaEditor and press **F7**. It should finish with 0 errors.
4. In MT5, right-click **Indicators** in the Navigator and choose **Refresh**.
5. Drag **FVG_Gaps** onto an XAUUSD chart. Any timeframe works, because it always reads 15-minute bars.

## Selecting a gap

Only the selected gap shows its V marks and levels.

- **TradingView:** hover over the indicator's name, click the **three dots**, choose **Reset points**, then click on the gap you want.
- **MT5:** click the gap's box. Click it again to hide the levels.

![Reset points](docs/images/reset.png)

## Reading the chart

| What you see | What it means |
|---|---|
| Red box | Sell gap that has reached V1, V2 or V3 (darker with each stage) |
| Green box | Buy gap that has reached V1, V2 or V3 (darker with each stage) |
| Grey box (hidden by default) | V1 went past the break margin. It needs V2 first |
| Blue outline | The gap you selected |
| Box reaches the latest candle | Live: waiting for a retest, or in a test now |
| Box ends earlier | Price must close back through the gap first |

Arrows are past retests replayed by the rules, not trades on an account. Up is a buy test and down is a sell test.

| Arrow colour | How the test ended |
|---|---|
| Green | Reached its target |
| Red | Stopped out |
| Grey | Closed at 15:58 ET |
| Blue | Still running |

## Settings

| Setting | Default | Notes |
|---|---|---|
| Gap life | 20 days | Leave as is |
| Bars searched back for the external high | 192 | Leave as is |
| Swing strength for the external low | 16 | Leave as is |
| Max break margin (V1-only gaps) | 0.2 ATR14 | Leave as is |
| Consolidation cut | 0.0458 | Leave as is |
| Show gaps that are not traded | Off | Shows the grey boxes |
| Show tests from the last days | 5 | The selected gap shows all its tests |
| Level names | Left | Left, center or right |
| Levels (TradingView only) | Gap I click | Also live gaps, nearest live gap (waiting for a retest or in a test), or none |
| Spread for the stop (TradingView only) | 0.30 | MT5 reads the real spread |
| Colours | Red and green | Boxes and V marks can be changed |

The settings marked "Leave as is" change which gaps appear. Keep them the same so everyone sees the same gaps.

## Limits

- Built and tested on gold only.
- Prices differ a little between brokers, so the same gap can sit slightly higher or lower on each platform.
- A coloured gap is not a signal. The decision stays with the trader.

## Changing it

A change to any rule needs a new version number and a line in [CHANGELOG.md](CHANGELOG.md), on both platforms if both are affected.

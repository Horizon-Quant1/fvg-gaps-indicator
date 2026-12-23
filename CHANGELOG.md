# Changelog

## 1.33 (TradingView only)
- "Nearest live gap" now also counts a gap that is already in a test. Rules unchanged.

## 1.32
- Break margin for V1-only gaps set to 0.2 ATR14 on both platforms.

## 1.31
- If the main range's low (high for buy gaps) breaks before the gap forms, the range is rebuilt from that break.
- Main range and Inner range shown separately.
- V marks and levels show only for the selected gap.
- Level names can sit left, center or right.
- Fixed the MT5 compile errors from the missing `ET()` function.

# Definitions

Written for a sell gap. For a buy gap, highs become lows and lows become highs. Times are New York (ET). Pictures use OANDA, Exness or MetaQuotes gold prices, as each one says.

## One gap from start to finish
![The 5 November gap](images/example.png)

## Fair value gap
Three candles where the first and third don't overlap. The space between them is the gap. It is kept for 20 days.

## Main range (external high and low)
- **High:** the last high before price stopped pumping up. In code, the highest high of the last 192 fifteen-minute bars.
- **Low:** the last higher low before that high, with 16 bars on each side.

If the low breaks before the gap forms, the range is rebuilt from the low of that break.

![Main range](images/mainrange.png)

## Inner range
The nearest unbroken swing high and low around the gap, inside the main range. For reading only. It does not decide which gaps are drawn.

![Inner range](images/inner.png)

## V1, first validation
Price comes back to the gap, then takes the nearby low before any 15-minute close above the gap. V1 only needs the nearby low, not the main range low.

![V1](images/v1.png)

## Break margin
How far V1 went past the nearby low, divided by ATR14. Up to 0.2 the gap is coloured. Beyond that it is grey until it reaches V2.

![Break margin](images/margin.png)

## V2, second validation
Price closes above the gap, tests it from above without a close below its midpoint, then takes the main range high.

![V2](images/v2.png)

## V3, confirmation
Price breaks the first target before going back above the high made at V2.

![V3](images/v3.png)

## Targets
- **Next target:** the nearest unbroken 15-minute low below the entry. It is the low-hanging fruit, so it gets priority.
- **First target:** the low left by the V1 move. The bigger objective.
- **Refreshed first target:** after price closes back through the gap, the end of the move that failed becomes the target for the next test.

![Targets](images/targets.png)

## Entry and stop
- **Entry:** a 15-minute close through the gap in the trade's direction, then the retest of its edge.
- **Stop:** the high of the gap's first candle, plus the spread.

![Entry and stop](images/entry.png)

## Consolidation cut
How far price ended up over the last 24 hours (96 bars), divided by how far it travelled. Below 0.0458, a retest is not counted as a test.

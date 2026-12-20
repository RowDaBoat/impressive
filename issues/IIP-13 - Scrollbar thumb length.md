# IIP-13 - Scrollbar thumb length
**Status:** Closed


## Problem
A scrollbar's thumb is `viewport / content` of the track, with no minimum: a 780 pixels tall list of 2,600 rows of 24 pixels gets a 10 pixels thumb, and longer lists less, hard to see and to grab. Themes have to add the minimum themselves.


## Solution
A built-in minimum length for the thumb along its axis (`minHeight` for `scrollbarClass and widgetVerticalClass > widgetThumbClass`, `minWidth` for horizontal ones). Dragging already uses the thumb's laid-out size, so it stays right.


## Resolution
A `minSize` style property: a box's minimum length along its parent's main axis, so one value serves rows and columns. Layout honors it when distributing and measuring. The default theme sets `minSize 20` on `scrollbarClass > widgetThumbClass`.

Setting the minimum alone would overflow the track, since grow is distributed before the minimum is applied. The scroll bar now sizes its parts in pixels from its last track length: the thumb is `track * viewport / content`, clamped between the minimum and the track, and the before and after parts split the rest by `offset / range`. Dragging already maps over `track - thumb`, so both ends are still reached exactly. On the first frame, with no track length yet, the parts fall back to the old fractions.

A click on the track still jumps the thumb to the cursor; paging by one view was left out. The example's Lists window shows a 10,000 row list with a usable thumb.

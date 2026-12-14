# IIP-13 - Scrollbar thumb length
**Status:** Open


## Problem
A scrollbar's thumb is `viewport / content` of the track, with no minimum: a 780 pixels tall list of 2,600 rows of 24 pixels gets a 10 pixels thumb, and longer lists less, hard to see and to grab. Themes have to add the minimum themselves.


## Solution
A built-in minimum length for the thumb along its axis (`minHeight` for `scrollbarClass and widgetVerticalClass > widgetThumbClass`, `minWidth` for horizontal ones). Dragging already uses the thumb's laid-out size, so it stays right.

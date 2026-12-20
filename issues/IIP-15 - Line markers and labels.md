# IIP-15 - Line markers and labels
**Status:** Open


## Requirement
Lines that connect boxes (flowcharts, node graphs, state machines) need to show their direction and what they mean: an arrowhead at an end, and a short text at a point along them, such as the input that leads from one box to the next.


## Solution
- Marker style properties for a line's start and end (none, arrow, dot), sized by its stroke width and following its tangent.
- A label on a line: text placed at a fraction of its length, optionally offset from it, styled like any text.

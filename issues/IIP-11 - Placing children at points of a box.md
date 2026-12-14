# IIP-11 - Placing children at points of a box
**Status:** Open


## Requirement
Apps need to place children at given points of a box, out of the flow: spans on a timeline, ticks on a ruler, markers on a bar, marks that may overlap.


## Solution
Absolute positioning against the parent: a child placed at a fraction of the parent's content box plus an offset (like `Anchor`), sized in fractions or pixels.

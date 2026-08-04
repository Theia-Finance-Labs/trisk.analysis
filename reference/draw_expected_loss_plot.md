# Generate Expected Loss Baseline-vs-Shock Plot

Draws expected loss as grouped (dodged) columns per segment, one column
for the baseline scenario and one for the shock scenario. Uses the
trajectory palette (mint baseline, orange shock) so the plot is visually
consistent with the other baseline/shock comparisons in the package.
Kept separate from \[draw_exposure_change_plot()\] because EL is a
positive level, not a signed change, so it must not be carved out of an
exposure reference bar.

## Usage

``` r
draw_expected_loss_plot(data_expected_loss_plot, x_var)
```

## Arguments

- data_expected_loss_plot:

  Prepared dataframe with columns \`el_type\` (values \`baseline\` /
  \`shock\`), \`el_value\`, and the \`x_var\` grouping column.

- x_var:

  Grouping variable for the x-axis (typically \`sector\`).

## Value

A ggplot object showing baseline-vs-shock expected loss per segment.

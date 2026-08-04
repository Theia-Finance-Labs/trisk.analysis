# Financial Risk Visualization via Expected Loss Plot

Generates a plot that visualizes expected loss (EL = EAD \* LGD \* PD)
per segment as side-by-side baseline-versus-shock bars. Because EL is a
strictly positive level (not a signed change), it is drawn as grouped
columns rather than reusing the exposure-change carve-out geometry, so
the shock's effect on loss reads directly from the height difference
between the two bars.

## Usage

``` r
pipeline_trisk_expected_loss_plot(
  analysis_data,
  facet_var = "sector",
  granularity = c("sector")
)
```

## Arguments

- analysis_data:

  Dataframe with financial exposure and expected loss data, segmented by
  various categories.

- facet_var:

  Categorical variable for segmenting the data on the x-axis, enabling
  detailed risk analysis across segments.

- granularity:

  Character vector specifying the grouping columns for aggregation.

## Value

A ggplot object displaying expected loss segmented by \`facet_var\`,
crucial for risk management decisions.

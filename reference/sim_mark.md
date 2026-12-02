# Define a Time-Varying Covariate for `sim_model()`

`sim_mark` builds a covariate, such as a lab value measured at visits,
that is drawn at baseline and redrawn whenever one of the `update`
processes fires. It stays constant between those events. In
[`simulate_events()`](https://github.com/BjarkeHautop/simevent/reference/simulate_events.md)
output, each row holds its value after that row's event, and a
`<name>_0` column holds its baseline value;
[`format_interval_data()`](https://github.com/BjarkeHautop/simevent/reference/format_interval_data.md)'s
`mark_cols` turns these into the value in force during each interval.
Inside a
[`sim_effect()`](https://github.com/BjarkeHautop/simevent/reference/sim_effect.md)
formula, the baseline value is `<name>(0)`.

## Usage

``` r
sim_mark(init, update, draw)
```

## Arguments

- init:

  Function of `N` giving the initial values, as for
  [`sim_covariate()`](https://github.com/BjarkeHautop/simevent/reference/sim_covariate.md).
  Covariates defined after the mark see its initial value.

- update:

  Character. Names of the `"transient"`
  [`sim_process()`](https://github.com/BjarkeHautop/simevent/reference/sim_process.md)es
  whose events redraw the mark.

- draw:

  Function returning the new values. It may take `N` (number of
  individuals updated), `lp` (their linear predictor, `0` if no effect
  goes into the mark), `value` (their value of the mark before the
  event) and `event` (the name of the process that fired, one of
  `update`), e.g. `function(value) pmin(value + 1, 3)` for a count.

## Value

An object of class `sim_mark`, for use in
[`sim_model()`](https://github.com/BjarkeHautop/simevent/reference/sim_model.md).

## Details

What a new value depends on is given by
[`sim_effect()`](https://github.com/BjarkeHautop/simevent/reference/sim_effect.md)s
with the mark as `to`: at each update, their `coef * from` terms are
summed into a linear predictor `lp` and passed to `draw`, e.g. as the
mean of [`stats::rnorm()`](https://rdrr.io/r/stats/Normal.html). In
these effects, `t` is the time of the triggering event. A mark or count
that changes at that event, the mark itself included, can't be written
by its plain name, e.g. `bp`, since it would be unclear whether its
value before or after the event is meant. Instead, write
`bp(event_time(visit, -1))` for its value at the previous visit
([`event_time()`](https://github.com/BjarkeHautop/simevent/reference/event_time.md)
doesn't count the triggering event), or, for a mark updated by several
processes, e.g. `bp(event_time(c(visit, lab), -1))`. For another mark
redrawn at the same event, `bp(t)` is its value after it, e.g. for a
treatment decided from the blood pressure just measured. Likewise,
`visit(t)` counts the current visit.

## See also

[`sim_model()`](https://github.com/BjarkeHautop/simevent/reference/sim_model.md),
[`sim_covariate()`](https://github.com/BjarkeHautop/simevent/reference/sim_covariate.md),
[`sim_effect()`](https://github.com/BjarkeHautop/simevent/reference/sim_effect.md)

## Examples

``` r
# Blood pressure measured at each visit, lowered by treatment and driving
# both treatment initiation and stroke:
model <- sim_model(
  age = sim_covariate(function(N) rnorm(N, mean = 60, sd = 10)),
  visit = sim_process("transient", eta = 1, nu = 1),
  bp = sim_mark(
    init = function(N, age) rnorm(N, 130 + 0.5 * (age - 60), 12),
    update = "visit",
    draw = function(N, lp) rnorm(N, mean = 130 + lp, sd = 6)
  ),
  treatment = sim_process("transient", eta = 0.05, nu = 1, limit = 1),
  stroke = sim_process("terminal", eta = 0.01, nu = 1.2),
  effects = list(
    sim_effect(bp ~ bp(event_time(visit, -1)) - 130, coef = 0.8),
    sim_effect(bp ~ treatment, coef = -2),
    sim_effect(treatment ~ bp - 130, coef = 0.08),
    sim_effect(stroke ~ bp - 130, coef = 0.03),
    sim_effect(stroke ~ treatment, coef = -0.2)
  )
)
summary(model)
#> <sim_model> covariates
#>  name     kind
#>   age baseline
#>    bp     mark
#> 
#> <sim_model> processes
#>       name      type baseline  eta  nu limit
#>      visit transient  weibull 1.00 1.0   Inf
#>  treatment transient  weibull 0.05 1.0     1
#>     stroke  terminal  weibull 0.01 1.2   Inf
#> 
#> <sim_model> effects
#>                             from        to  coef
#>  bp(event_time(visit, -1)) - 130        bp  0.80
#>                        treatment        bp -2.00
#>                         bp - 130 treatment  0.08
#>                         bp - 130    stroke  0.03
#>                        treatment    stroke -0.20
head(simulate_events(model, n = 5, max_cens = 5), 10)
#> Key: <id>
#>        id      time     event      age       bp     bp_0 visit treatment
#>     <int>     <num>    <fctr>    <num>    <num>    <num> <num>     <num>
#>  1:     1 0.5588560     visit 57.04180 123.2764 127.4741     1         0
#>  2:     1 1.2045683     visit 57.04180 121.2282 127.4741     2         0
#>  3:     1 1.9618207     visit 57.04180 134.1438 127.4741     3         0
#>  4:     1 2.0084166     visit 57.04180 125.8041 127.4741     4         0
#>  5:     1 3.7267018     visit 57.04180 129.4679 127.4741     5         0
#>  6:     1 4.1736801     visit 57.04180 134.9647 127.4741     6         0
#>  7:     1 4.4557553     visit 57.04180 119.6530 127.4741     7         0
#>  8:     1 5.0000000  max_cens 57.04180 119.6530 127.4741     7         0
#>  9:     2 0.3967493     visit 78.11898 156.1985 158.9130     1         0
#> 10:     2 1.9714521 treatment 78.11898 156.1985 158.9130     1         1

# A mark set by rules rather than drawn: the comorbidity score recorded at
# each readmission, split by the score recorded (readmit_low and
# readmit_high), and the number of readmissions so far, counted up to 2.
# draw() gets the value before the event and the process that fired:
model <- sim_model(
  score0 = sim_covariate(function(N) rbinom(N, 1, 0.3)),
  readmit_low = sim_process("transient", eta = 0.3, nu = 1),
  readmit_high = sim_process("transient", eta = 0.2, nu = 1),
  death = sim_process("terminal", eta = 0.05, nu = 1),
  score = sim_mark(
    init = function(N, score0) score0,
    update = c("readmit_low", "readmit_high"),
    draw = function(event) as.numeric(event == "readmit_high")
  ),
  readmissions = sim_mark(
    init = function(N) rep(0, N),
    update = c("readmit_low", "readmit_high"),
    draw = function(value) pmin(value + 1, 2)
  ),
  effects = list(
    sim_effect(death ~ score + readmissions, coef = c(1, 0.5))
  )
)
head(simulate_events(model, n = 5, max_cens = 5), 10)
#> Key: <id>
#>        id      time        event score0 score score_0 readmissions
#>     <int>     <num>       <fctr>  <int> <num>   <int>        <num>
#>  1:     1 0.4473329  readmit_low      1     0       1            1
#>  2:     1 0.5740711 readmit_high      1     1       1            2
#>  3:     1 1.6000571        death      1     1       1            2
#>  4:     2 4.1881770  readmit_low      1     0       1            1
#>  5:     2 5.0000000     max_cens      1     0       1            1
#>  6:     3 0.5364544  readmit_low      0     0       0            1
#>  7:     3 2.4964673  readmit_low      0     0       0            2
#>  8:     3 2.8378983  readmit_low      0     0       0            2
#>  9:     3 3.0127709  readmit_low      0     0       0            2
#> 10:     3 3.9272575        death      0     0       0            2
#>     readmissions_0 readmit_low readmit_high
#>              <num>       <num>        <num>
#>  1:              0           1            0
#>  2:              0           1            1
#>  3:              0           1            1
#>  4:              0           1            0
#>  5:              0           1            0
#>  6:              0           1            0
#>  7:              0           2            0
#>  8:              0           3            0
#>  9:              0           4            0
#> 10:              0           4            0
```

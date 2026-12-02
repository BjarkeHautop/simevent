# Simulate Event History Data from a `sim_model()`

`simulate_events` simulates multistate event history data from a
[`sim_model()`](https://github.com/BjarkeHautop/simevent/reference/sim_model.md)
specification.

## Usage

``` r
simulate_events(
  model,
  n,
  intervene = list(),
  cens = 1,
  max_cens = Inf,
  time_step = 0.01,
  seed = NULL
)
```

## Arguments

- model:

  A
  [`sim_model()`](https://github.com/BjarkeHautop/simevent/reference/sim_model.md).

- n:

  Integer. Number of individuals to simulate.

- intervene:

  Named list of interventions. A covariate or mark name fixes it to the
  given single value for everyone, for all time; a process name
  multiplies that process's hazard by the given non-negative number.

- cens:

  Non-negative numeric. Multiplier on censoring hazards; `0` turns
  censoring off. Default 1.

- max_cens:

  Positive numeric, length 1 or `n`, or a function of baseline
  covariates (by name) giving one per individual. End of follow-up:
  anyone still followed is censored then, with `event = "max_cens"`.
  Default `Inf`. Follow-up also ends at the last `time` of any
  [`sim_process()`](https://github.com/BjarkeHautop/simevent/reference/sim_process.md)
  `cumhaz` curve.

- time_step:

  Numeric. Grid step on which
  [`sim_effect()`](https://github.com/BjarkeHautop/simevent/reference/sim_effect.md)s
  using `t` are evaluated; ignored if none do. Smaller is more accurate
  but slower. Default `0.01`.

- seed:

  Integer. Random seed. Default `NULL` (no seed set).

## Value

A `data.table` with one row per event: `id`, `time`, `event` (factor
naming the process, or `"max_cens"`), the covariates (each
[`sim_mark()`](https://github.com/BjarkeHautop/simevent/reference/sim_mark.md)
followed by its baseline value, as `<name>_0`), and each `"transient"`
process's number of events so far.

## See also

[`sim_model()`](https://github.com/BjarkeHautop/simevent/reference/sim_model.md),
[`event_risk()`](https://github.com/BjarkeHautop/simevent/reference/event_risk.md)

## Examples

``` r
# An illness-death model: "age" is a plain covariate, "treated" is a
# second covariate whose generator depends on age, "illness" is a
# transient process capped at 2 events (limit = 2, e.g. two distinct
# relapse diagnoses) that can itself raise the death hazard, and "checkup"
# is an unlimited (limit = Inf) transient process.
model <- sim_model(
  age = sim_covariate(function(N) rnorm(N, mean = 50, sd = 10)),
  treated = sim_covariate(function(N, age) rbinom(N, 1, plogis(-2 + 0.03 * age))),
  censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
  illness = sim_process("transient", eta = 0.15, nu = 1.2, limit = 2),
  checkup = sim_process("transient", eta = 0.2, nu = 1),
  death = sim_process("terminal", eta = 0.1, nu = 1.1),
  effects = list(
    sim_effect(death ~ age, coef = 0.03),
    sim_effect(death ~ treated, coef = -0.5),
    sim_effect(death ~ illness, coef = 1.2),
    sim_effect(death ~ checkup, coef = 0.8)
  )
)
data <- simulate_events(model, n = 100)
head(data)
#> Key: <id>
#>       id      time   event      age treated illness checkup
#>    <int>     <num>  <fctr>    <num>   <int>   <num>   <num>
#> 1:     1 0.3784523 checkup 50.92097       0       0       1
#> 2:     1 0.4108885   death 50.92097       0       0       1
#> 3:     2 3.7710662   death 57.72260       1       0       0
#> 4:     3 2.0522095   death 56.48100       0       0       0
#> 5:     4 1.3947266   death 54.39510       0       0       0
#> 6:     5 4.2723640   death 43.46506       1       0       0

# illness has fired at most twice for everyone (limit = 2):
all(data$illness <= 2)
#> [1] TRUE

# Double the censoring rate (cens scales every "censoring"-type process),
# halve the death hazard, and fix everyone's treatment status to 1:
data_intervened <- simulate_events(
  model,
  n = 100,
  cens = 2,
  intervene = list(death = 0.5, treated = 1)
)
head(data_intervened)
#> Key: <id>
#>       id     time     event      age treated illness checkup
#>    <int>    <num>    <fctr>    <num>   <num>   <num>   <num>
#> 1:     1 1.784397 censoring 42.89798       1       0       0
#> 2:     2 1.031430   illness 41.21278       1       1       0
#> 3:     2 1.333057   illness 41.21278       1       2       0
#> 4:     2 1.637793     death 41.21278       1       2       0
#> 5:     3 1.104528   illness 47.53533       1       1       0
#> 6:     3 2.585809     death 47.53533       1       1       0
```

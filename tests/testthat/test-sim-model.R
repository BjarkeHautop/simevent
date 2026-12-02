test_that("sim_covariate/sim_process/sim_effect validate their inputs", {
  expect_error(sim_covariate(1), "function")
  expect_error(sim_covariate(function(n) rnorm(n)), "formal argument named 'N'")
  expect_s3_class(sim_covariate(function(N) rnorm(N)), "sim_covariate")
  expect_s3_class(
    sim_covariate(function(N, age) rnorm(N) + age),
    "sim_covariate"
  )

  expect_error(sim_process("bogus", eta = 0.1, nu = 1.1), "type")
  expect_error(sim_process("terminal", eta = -1, nu = 1.1), ">= 0")
  expect_s3_class(sim_process("terminal", eta = 0.1, nu = 1.1), "sim_process")

  expect_error(sim_effect("a", 1), "formula")
  expect_error(sim_effect(~a, 1), "`to ~ from`")
  expect_error(sim_effect(log(b) ~ a, 1), "`to ~ from`")
  expect_s3_class(sim_effect(b ~ a, 1), "sim_effect")

  expect_error(sim_derived(function(N, region) region), "should not take 'N'")
  expect_error(sim_derived(function() 1), "at least one other covariate")
  expect_s3_class(
    sim_derived(function(region) as.numeric(region == 2)),
    "sim_derived"
  )
})

test_that("sim_model validates node types, effect endpoints, and requires a process", {
  cov <- sim_covariate(function(N) rnorm(N))
  proc <- sim_process("terminal", eta = 0.1, nu = 1.1)

  expect_error(sim_model(a = 1, d = proc), "sim_covariate\\(\\),")
  expect_error(sim_model(a = cov), "at least one sim_process")
  expect_error(
    sim_model(a = cov, d = proc, effects = list(sim_effect(nope ~ a, 1))),
    "not one"
  )
  expect_error(
    sim_model(a = cov, d = proc, effects = list(sim_effect(a ~ d, 1))),
    "not one"
  )
  # jarl-ignore duplicated_arguments: testing duplicated node names
  expect_error(sim_model(a = cov, a = proc), "unique")

  expect_error(
    sim_model(
      a = cov,
      d = proc,
      effects = list(sim_effect(d ~ (bogus + 1), 1))
    ),
    "not found in model: bogus"
  )
  g <- sim_model(
    a = cov,
    d = proc,
    effects = list(sim_effect(d ~ a^2, 1), sim_effect(d ~ t >= 0, 0.1))
  )
  expect_s3_class(g, "sim_model")

  model <- sim_model(a = cov, d = proc, effects = list(sim_effect(d ~ a, 1)))
  expect_s3_class(model, "sim_model")
  expect_named(model$covariates, "a")
  expect_named(model$processes, "d")
  expect_output(print(model), "sim_model")
})

test_that("sim_model validates sim_derived() dependency ordering", {
  region <- sim_covariate(function(N) sample(1:3, N, replace = TRUE))
  region2 <- sim_derived(function(region) as.numeric(region == 2))
  proc <- sim_process("terminal", eta = 0.1, nu = 1.1)

  expect_error(
    sim_model(region2 = region2, region = region, d = proc),
    "must be an earlier"
  )
  expect_error(
    sim_model(region2 = region2, d = proc),
    "must be an earlier"
  )

  model <- sim_model(
    region = region,
    region2 = region2,
    d = proc,
    effects = list(sim_effect(d ~ region2, 1))
  )
  expect_s3_class(model, "sim_model")
  expect_named(model$covariates, c("region", "region2"))
})

test_that("simulate_events recovers categorical-level effects via sim_derived", {
  withr::local_seed(1405)

  model <- sim_model(
    region = sim_covariate(function(N) {
      sample(1:3, N, replace = TRUE, prob = c(0.5, 0.3, 0.2))
    }),
    region2 = sim_derived(function(region) as.numeric(region == 2)),
    region3 = sim_derived(function(region) as.numeric(region == 3)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    effects = list(
      sim_effect(death ~ region2, coef = 1.2),
      sim_effect(death ~ region3, coef = -0.8)
    )
  )
  data <- simulate_events(model, n = 8000)

  expect_setequal(
    names(data),
    c("id", "time", "event", "region", "region2", "region3")
  )
  expect_in(data$region2, c(0, 1))

  fit <- coxph(Surv(time, event == "death") ~ factor(region), data = data)
  ci <- confint(fit)
  expect_true(ci["factor(region)2", 1] <= 1.2 & 1.2 <= ci["factor(region)2", 2])
  expect_true(
    ci["factor(region)3", 1] <= -0.8 & -0.8 <= ci["factor(region)3", 2]
  )
})

test_that("simulate_events's intervene fixes a sim_derived() covariate too", {
  model <- sim_model(
    region = sim_covariate(function(N) sample(1:3, N, replace = TRUE)),
    region2 = sim_derived(function(region) as.numeric(region == 2)),
    d = sim_process("terminal", eta = 0.1, nu = 1.1),
    effects = list(sim_effect(d ~ region2, 1))
  )
  data <- simulate_events(model, n = 50, intervene = list(region2 = 1))

  expect_in(data$region2, 1)
})

test_that("simulate_events adds no columns for a model without covariates", {
  withr::local_seed(1405)
  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1)
  )
  data <- simulate_events(model, n = 50)

  expect_setequal(names(data), c("id", "time", "event"))
})

test_that("simulate_events recovers effect coefficients", {
  withr::local_seed(1405)

  model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.4)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    effects = list(
      sim_effect(death ~ L0, 1.5),
      sim_effect(censoring ~ L0, -0.5)
    )
  )
  data <- simulate_events(model, n = 4000)

  expect_setequal(names(data), c("id", "time", "event", "L0"))

  fit_death <- coxph(Surv(time, event == "death") ~ L0, data = data)
  expect_true(confint(fit_death)[1, 1] <= 1.5 & 1.5 <= confint(fit_death)[1, 2])

  fit_cens <- coxph(Surv(time, event == "censoring") ~ L0, data = data)
  expect_true(confint(fit_cens)[1, 1] <= -0.5 & -0.5 <= confint(fit_cens)[1, 2])
})

test_that("simulate_events recovers effects from and into a transient process", {
  model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.5)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1),
    relapse = sim_process("transient", eta = 0.3, nu = 1, limit = 3),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(
      sim_effect(death ~ L0, 0.5),
      sim_effect(death ~ relapse, 0.7),
      sim_effect(relapse ~ L0, -0.5)
    )
  )
  data <- simulate_events(model, n = 3000, seed = 1)
  data_int <- format_interval_data(data, proc_cols = "relapse")

  fit_death <- coxph(
    Surv(tstart, tstop, event == "death") ~ L0 + relapse,
    data = data_int
  )
  expect_ci_covers(fit_death, c(0.5, 0.7))

  # Only rows still at risk of relapse (below its limit).
  fit_relapse <- coxph(
    Surv(tstart, tstop, event == "relapse") ~ L0,
    data = data_int[data_int$relapse < 3, ]
  )
  expect_ci_covers(fit_relapse, -0.5)
})

test_that("simulate_events recovers an effect that changes with t", {
  model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.5)),
    death = sim_process("terminal", eta = 0.2, nu = 1),
    effects = list(sim_effect(death ~ L0 * (t < 2), coef = 1))
  )
  data <- simulate_events(model, n = 3000, seed = 1)

  fit <- coxph(
    Surv(tstart, tstop, event == "death") ~ L0:strata(t_group),
    data = format_interval_data(data, split_at = 2)
  )
  expect_ci_covers(fit, c(1, 0))
})

test_that("simulate_events recovers an effect of time since a k-th event", {
  # Death hazard is raised only in the year after the second relapse.
  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.05, nu = 1),
    relapse = sim_process("transient", eta = 0.5, nu = 1, limit = 3),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(
      sim_effect(
        death ~ relapse >= 2 & t - event_time(relapse, 2) < 1,
        coef = 1.5
      )
    )
  )
  data <- simulate_events(model, n = 3000, seed = 1)

  second <- data[data$event == "relapse" & data$relapse == 2, c("id", "time")]
  ended <- data.frame(id = second$id, time = second$time + 1)
  base <- follow_up(data)
  tv <- tmerge(base, base, id = id, death = event(futime, death))
  tv <- tmerge(tv, second, id = id, started = tdc(time))
  tv <- tmerge(tv, ended, id = id, ended = tdc(time))

  fit <- coxph(Surv(tstart, tstop, death) ~ I(started - ended), data = tv)
  expect_ci_covers(fit, 1.5)
})

test_that("simulate_events recovers an effect of time since the latest event", {
  # Death hazard is raised for half a time unit after every visit.
  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.05, nu = 1),
    visit = sim_process("transient", eta = 0.5, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(
      sim_effect(death ~ visit > 0 & t - event_time(visit, -1) < 0.5, 1)
    )
  )
  data <- simulate_events(model, n = 3000, seed = 1)

  # Number of open half-unit windows; overlapping windows still mean "within
  # 0.5 of the last visit".
  visits <- data[data$event == "visit", c("id", "time")]
  windows <- rbind(
    data.frame(id = visits$id, time = visits$time, change = 1),
    data.frame(id = visits$id, time = visits$time + 0.5, change = -1)
  )
  base <- follow_up(data)
  tv <- tmerge(base, base, id = id, death = event(futime, death))
  tv <- tmerge(tv, windows, id = id, open = cumtdc(time, change))

  fit <- coxph(Surv(tstart, tstop, death) ~ I(open > 0), data = tv)
  expect_ci_covers(fit, 1)
})

test_that("simulate_events: a threshold sim_effect() fires specifically on the k-th jump", {
  withr::local_seed(1)

  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.01, nu = 1),
    relapse = sim_process("transient", eta = 0.3, nu = 1, limit = 5),
    death = sim_process("terminal", eta = 0.01, nu = 1),
    effects = list(sim_effect(death ~ relapse == 3, coef = 8))
  )
  data <- simulate_events(model, n = 2000)

  deaths <- data[data$event == "death", ]
  expect_gt(nrow(deaths), 0)
  # A large jump in the death hazard right at relapse == 3 should mean most
  # deaths happen exactly there, not before or after.
  expect_gt(mean(deaths$relapse == 3), 0.8)
})

test_that("sim_effect() expressions use functions from the formula's environment", {
  make_effect <- function() {
    centred <- function(x) x - 60
    sim_effect(death ~ centred(age), coef = 0.03)
  }
  model <- sim_model(
    age = sim_covariate(function(N) rep(70, N)),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(make_effect())
  )
  phi <- .sim_process_hazard_multipliers(
    model$effects,
    covariates = list(age = 70),
    event_counts = list(death = 0),
    process_names = "death"
  )
  expect_equal(phi[[1, "death"]], exp(0.3))
})

test_that("simulate_events reports named transient-process event counts", {
  withr::local_seed(1405)

  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    relapse = sim_process("transient", eta = 0.2, nu = 1),
    effects = list(sim_effect(death ~ relapse, 0.8))
  )
  data <- simulate_events(model, n = 500)

  expect_setequal(names(data), c("id", "time", "event", "relapse"))
  expect_gte(min(data$relapse), 0)
  expect_gt(max(data$relapse), 0)
})

test_that("simulate_events intervene fixes covariates and scales process intensities", {
  withr::local_seed(1405)

  model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.4)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1)
  )

  data_fixed <- simulate_events(model, n = 100, intervene = list(L0 = 1))
  expect_in(data_fixed$L0, 1)

  data_base <- simulate_events(model, n = 5000)
  data_high <- simulate_events(model, n = 5000, intervene = list(death = 10))
  expect_gt(
    mean(data_high$event == "death"),
    mean(data_base$event == "death")
  )

  expect_error(
    simulate_events(model, n = 10, intervene = list(bogus = 1)),
    "unknown name"
  )
  expect_error(
    simulate_events(model, n = 10, intervene = list(death = -1)),
    "intervene\\$death"
  )
  expect_error(
    simulate_events(model, n = 10, intervene = list(L0 = c(0, 1))),
    "intervene\\$L0"
  )
})

test_that("sim_process requires a valid type", {
  expect_error(sim_process(eta = 0.1, nu = 1), "type")
})

test_that("simulate_events validates its numeric arguments", {
  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1)
  )

  expect_error(simulate_events(model, n = 10, cens = -1), "cens")
  expect_error(simulate_events(model, n = 10, max_cens = 0), "max_cens")
  expect_error(simulate_events(model, n = 10, max_cens = -1), "max_cens")
  expect_no_error(simulate_events(model, n = 10, cens = 0, max_cens = 5))
})

test_that("simulate_events's transient process is unlimited by default", {
  withr::local_seed(1405)

  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.05, nu = 1),
    death = sim_process("terminal", eta = 0.05, nu = 1),
    illness = sim_process("transient", eta = 0.3, nu = 1)
  )
  data <- simulate_events(model, n = 500)

  expect_gt(max(data$illness), 1)
})

test_that("simulate_events's transient process respects limit = 1", {
  withr::local_seed(1405)

  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.05, nu = 1),
    death = sim_process("terminal", eta = 0.05, nu = 1),
    illness = sim_process("transient", eta = 1, nu = 1, limit = 1)
  )
  data <- simulate_events(model, n = 500)

  expect_lte(max(data$illness), 1)
})

test_that("simulate_events's transient process respects a custom limit", {
  withr::local_seed(1405)

  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.05, nu = 1),
    death = sim_process("terminal", eta = 0.05, nu = 1),
    illness = sim_process("transient", eta = 1, nu = 1, limit = 2)
  )
  data <- simulate_events(model, n = 500)

  expect_equal(max(data$illness), 2)
})

test_that("sim_model_from_fits recovers the fitted event-type distribution", {
  withr::local_seed(1405)
  observed_data <- sim_cr_data(2000)

  fits <- list(
    censoring = coxph(
      Surv(time, event == "censoring") ~ L0 + A0,
      data = observed_data
    ),
    cause1 = coxph(
      Surv(time, event == "cause1") ~ L0 + A0,
      data = observed_data
    ),
    cause2 = coxph(
      Surv(time, event == "cause2") ~ L0 + A0,
      data = observed_data
    )
  )
  types <- c(censoring = "censoring", cause1 = "terminal", cause2 = "terminal")

  model <- sim_model_from_fits(fits, observed_data, types)
  expect_s3_class(model, "sim_model")

  new_data <- simulate_events(model, n = 5000)
  expect_setequal(names(new_data), c("id", "time", "event", "L0", "A0"))

  causes <- c("censoring", "cause1", "cause2")
  observed_props <- prop.table(table(observed_data$event))
  simulated_props <- prop.table(table(new_data$event))
  expect_equal(
    as.numeric(observed_props[causes]),
    as.numeric(simulated_props[causes]),
    tolerance = 0.05
  )
})

test_that("sim_model_from_fits builds sim_derived() dummies for a factor covariate", {
  withr::local_seed(1405)
  observed_data <- sim_cr_data(3000)
  observed_data$region <- factor(sample(
    c("a", "b", "c"),
    nrow(observed_data),
    replace = TRUE,
    prob = c(0.5, 0.3, 0.2)
  ))

  fits <- list(
    censoring = coxph(
      Surv(time, event == "censoring") ~ L0 + region,
      data = observed_data
    ),
    cause1 = coxph(
      Surv(time, event == "cause1") ~ L0 + region,
      data = observed_data
    ),
    cause2 = coxph(Surv(time, event == "cause2") ~ L0, data = observed_data)
  )
  types <- c(censoring = "censoring", cause1 = "terminal", cause2 = "terminal")

  model <- sim_model_from_fits(fits, observed_data, types)
  expect_named(
    model$covariates,
    c(".row", "L0", "region", "regionb", "regionc")
  )

  new_data <- simulate_events(model, n = 3000)
  expect_setequal(
    names(new_data),
    c("id", "time", "event", "L0", "region", "regionb", "regionc")
  )
  expect_in(new_data$region, 1:3)
  expect_equal(new_data$regionb, as.numeric(new_data$region == 2))
  expect_equal(new_data$regionc, as.numeric(new_data$region == 3))
})

test_that("sim_model_from_fits validates types/fits/limits", {
  data <- sim_cr_data(100)
  fit <- coxph(Surv(time, event == "censoring") ~ L0, data = data)

  expect_error(
    sim_model_from_fits(list(a = fit), data, c(b = "censoring")),
    "permutation"
  )
  expect_error(
    sim_model_from_fits(list(a = fit), data, c(a = "bogus")),
    "subset"
  )
  expect_error(
    sim_model_from_fits(
      list(a = "not a fit"),
      data,
      c(a = "censoring")
    ),
    "coxph"
  )
})

test_that("sim_model_from_fits wires a cross-process effect, not a bogus covariate", {
  withr::local_seed(1405)

  observed_model <- sim_model(
    L0 = sim_covariate(function(N) runif(N)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    relapse = sim_process("transient", eta = 0.3, nu = 1),
    effects = list(
      sim_effect(death ~ L0, 0.5),
      sim_effect(death ~ relapse, 0.9)
    )
  )
  observed_data <- simulate_events(observed_model, n = 500)

  fits <- list(
    censoring = coxph(
      Surv(time, event == "censoring") ~ L0,
      data = observed_data
    ),
    death = coxph(
      Surv(time, event == "death") ~ L0 + relapse,
      data = observed_data
    ),
    relapse = coxph(Surv(time, event == "relapse") ~ 1, data = observed_data)
  )
  types <- c(censoring = "censoring", death = "terminal", relapse = "transient")

  model <- sim_model_from_fits(fits, observed_data, types)

  # relapse must be a process node, not a baseline covariate rebuilt from
  # its (meaningless, since it's a running count, not a fixed baseline
  # value) observed values.
  expect_named(model$covariates, c(".row", "L0"))
  expect_named(model$processes, c("censoring", "death", "relapse"))

  effect_pairs <- vapply(
    model$effects,
    function(e) paste(e$from, e$to, sep = "->"),
    character(1)
  )
  expect_contains(effect_pairs, "relapse->death")

  new_data <- simulate_events(model, n = 100)
  expect_setequal(names(new_data), c("id", "time", "event", "L0", "relapse"))

  limited <- sim_model_from_fits(fits, observed_data, types, c(relapse = 2))
  expect_equal(limited$processes$relapse$limit, 2)
  expect_equal(model$processes$relapse$limit, Inf)
})

test_that("sim_model_from_fits resamples observed covariate rows jointly", {
  withr::local_seed(1405)
  observed_model <- sim_model(
    L0 = sim_covariate(function(N) runif(N)),
    A0 = sim_covariate(function(N, L0) rbinom(N, 1, plogis(-3 + 6 * L0))),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    effects = list(sim_effect(death ~ L0, 1))
  )
  observed_data <- simulate_events(observed_model, n = 1000)
  fits <- list(
    censoring = coxph(
      Surv(time, event == "censoring") ~ L0 + A0,
      observed_data
    ),
    death = coxph(Surv(time, event == "death") ~ L0 + A0, observed_data)
  )
  types <- c(censoring = "censoring", death = "terminal")

  model <- sim_model_from_fits(fits, observed_data, types)
  new_data <- simulate_events(model, n = 1000)

  expect_in(new_data$L0, observed_data$L0)
  expect_equal(
    cor(new_data$L0, new_data$A0),
    cor(observed_data$L0, observed_data$A0),
    tolerance = 0.1
  )
  expect_output(print(model), "2 covariate\\(s\\): L0, A0")
  expect_equal(summary(model)$covariates$name, c("L0", "A0"))
})

test_that("sim_model_from_fits uses one row per id", {
  withr::local_seed(1405)
  observed_model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.5)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    relapse = sim_process("transient", eta = 0.3, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    effects = list(sim_effect(relapse ~ L0, 1.5))
  )
  observed_data <- format_interval_data(
    simulate_events(observed_model, n = 2000),
    proc_cols = "relapse"
  )
  fits <- list(
    censoring = coxph(
      Surv(tstart, tstop, event == "censoring") ~ L0,
      observed_data
    ),
    relapse = coxph(
      Surv(tstart, tstop, event == "relapse") ~ L0,
      observed_data
    ),
    death = coxph(
      Surv(tstart, tstop, event == "death") ~ L0 + relapse,
      observed_data
    )
  )
  types <- c(censoring = "censoring", relapse = "transient", death = "terminal")

  model <- sim_model_from_fits(fits, observed_data, types)
  new_data <- simulate_events(model, n = 2000)

  expect_equal(
    mean(new_data$L0[!duplicated(new_data$id)]),
    0.5,
    tolerance = 0.1
  )
})

test_that("sim_model_from_fits handles transformed and interaction terms", {
  withr::local_seed(1405)
  observed_model <- sim_model(
    L0 = sim_covariate(function(N) runif(N)),
    A0 = sim_covariate(function(N) rbinom(N, 1, 0.5)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1)
  )
  observed_data <- simulate_events(observed_model, n = 500)
  fits <- list(
    censoring = coxph(Surv(time, event == "censoring") ~ L0, observed_data),
    death = coxph(
      Surv(time, event == "death") ~ L0 * A0 + I(L0^2),
      observed_data
    )
  )
  types <- c(censoring = "censoring", death = "terminal")

  expect_no_warning(model <- sim_model_from_fits(fits, observed_data, types))
  froms <- vapply(model$effects, `[[`, character(1), "from")
  expect_setequal(froms, c("L0", "A0", "I(L0^2)", "L0 * A0"))
  expect_s3_class(simulate_events(model, n = 50), "data.table")
})

test_that("sim_model_from_fits handles logical covariates and terms", {
  withr::local_seed(1405)
  observed_model <- sim_model(
    L0 = sim_covariate(function(N) runif(N)),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    relapse = sim_process("transient", eta = 0.5, nu = 1),
    effects = list(sim_effect(death ~ (relapse >= 1), 0.7))
  )
  observed_data <- simulate_events(observed_model, n = 500)
  observed_data$smoker <- observed_data$L0 > 0.5
  observed_data <- format_interval_data(observed_data, proc_cols = "relapse")
  fits <- list(
    censoring = coxph(Surv(time, event == "censoring") ~ smoker, observed_data),
    death = coxph(
      Surv(tstart, tstop, event == "death") ~ I(relapse >= 1) + smoker * L0,
      observed_data
    ),
    relapse = coxph(Surv(tstart, tstop, event == "relapse") ~ 1, observed_data)
  )
  types <- c(censoring = "censoring", death = "terminal", relapse = "transient")

  model <- sim_model_from_fits(fits, observed_data, types)
  froms <- vapply(model$effects, `[[`, character(1), "from")
  expect_setequal(
    froms,
    c("smoker", "I(relapse >= 1)", "L0", "smoker * L0")
  )
  expect_s3_class(simulate_events(model, n = 50), "data.table")
})

test_that("sim_model_from_fits errors on a fit with too few events", {
  data <- sim_cr_data(100)
  types <- c(censoring = "censoring", cause1 = "terminal")
  fits <- list(
    censoring = coxph(Surv(time, event == "bogus") ~ L0, data = data),
    cause1 = coxph(Surv(time, event == "cause1") ~ L0, data = data)
  )
  expect_error(sim_model_from_fits(fits, data, types), "no events")
})

test_that("sim_model rejects reserved names, missing terminal, and duplicate effects", {
  cov <- sim_covariate(function(N) rnorm(N))
  term <- sim_process("terminal", eta = 0.1, nu = 1.1)
  trans <- sim_process("transient", eta = 0.1, nu = 1.1)

  expect_error(sim_model(time = cov, d = term), "reserved: time")
  expect_error(sim_model(d = term, id = trans), "reserved: id")
  expect_error(sim_model(t = cov, d = term), "reserved: t")
  expect_error(
    sim_model(r = trans),
    "at least one sim_process\\(\"terminal\"\\)"
  )
  expect_error(
    sim_model(
      a = cov,
      d = term,
      effects = list(sim_effect(d ~ a, 1), sim_effect(d ~ a, 2))
    ),
    "duplicate sim_effect"
  )
})

test_that("sim_model rejects effects from censoring/terminal processes", {
  term <- sim_process("terminal", eta = 0.1, nu = 1.1)
  cens <- sim_process("censoring", eta = 0.1, nu = 1.1)
  trans <- sim_process("transient", eta = 0.1, nu = 1.1)

  expect_error(
    sim_model(d = term, r = trans, effects = list(sim_effect(r ~ d, 1))),
    "cannot use censoring/terminal process\\(es\\) d"
  )
  expect_error(
    sim_model(
      d = term,
      c = cens,
      effects = list(sim_effect(d ~ c == 1, 1))
    ),
    "cannot use censoring/terminal process\\(es\\) c"
  )
  # transient -> itself is allowed
  expect_no_error(
    sim_model(d = term, r = trans, effects = list(sim_effect(r ~ r, 0.1)))
  )
})

test_that("sim_model checks sim_covariate() generator arguments", {
  term <- sim_process("terminal", eta = 0.1, nu = 1.1)

  expect_error(
    sim_model(a = sim_covariate(function(N, zzz) rnorm(N)), d = term),
    "sim_covariate\\(\\) 'a' has argument\\(s\\) 'zzz'"
  )
  # forward reference
  expect_error(
    sim_model(
      a = sim_covariate(function(N, b) rnorm(N)),
      b = sim_covariate(function(N) rnorm(N)),
      d = term
    ),
    "'a' has argument\\(s\\) 'b'"
  )
  expect_no_error(
    sim_model(
      a = sim_covariate(function(N) rnorm(N)),
      b = sim_covariate(function(N, a) rnorm(N, a)),
      d = term
    )
  )
})

test_that("simulate_events is reproducible with seed and leaves the global RNG alone", {
  model <- sim_model(
    a = sim_covariate(function(N) rnorm(N)),
    c = sim_process("censoring", eta = 0.1, nu = 1.1),
    d = sim_process("terminal", eta = 0.1, nu = 1.1),
    effects = list(sim_effect(d ~ a, 0.5))
  )

  x <- simulate_events(model, n = 50, seed = 1)
  y <- simulate_events(model, n = 50, seed = 1)
  z <- simulate_events(model, n = 50, seed = 2)
  expect_equal(x, y)
  expect_false(isTRUE(all.equal(x, z)))

  withr::local_seed(10)
  expected <- runif(1)
  withr::local_seed(10)
  simulate_events(model, n = 50, seed = 1)
  expect_equal(runif(1), expected)

  expect_error(simulate_events(model, n = 5, seed = 1.5))
})

test_that("simulate_events labels events by process name, in declared order", {
  model <- sim_model(
    relapse = sim_process("transient", eta = 0.3, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1.1),
    censoring = sim_process("censoring", eta = 0.1, nu = 1.1)
  )
  data <- simulate_events(model, n = 200, seed = 1)

  expect_s3_class(data$event, "factor")
  expect_equal(levels(data$event), c("relapse", "death", "censoring"))
  # Each individual's last row, and only that row, ends follow-up.
  last <- data[, .SD[.N], by = id]
  expect_in(last$event, c("death", "censoring"))
  expect_equal(sum(data$event %in% c("death", "censoring")), 200)
})

test_that("simulate_events labels administrative censoring as max_cens", {
  # No "censoring" process: reaching max_cens must not be recorded as the
  # terminal process.
  model <- sim_model(death = sim_process("terminal", eta = 0.01, nu = 1))
  data <- simulate_events(model, n = 200, max_cens = 1, seed = 1)

  expect_equal(levels(data$event), c("death", "max_cens"))
  expect_in(data$event[data$time == 1], "max_cens")
  expect_in(data$event[data$time < 1], "death")
  expect_gt(sum(data$event == "max_cens"), 150)

  # Without max_cens, "max_cens" isn't a level at all.
  expect_equal(levels(simulate_events(model, n = 5, seed = 1)$event), "death")
})

test_that("simulate_events handles long histories", {
  # Hundreds of events per individual, with event_time() and a mark as a
  # function of time reading the whole history: nth counts visits, so at
  # each visit nth at the third-latest visit is 2 less than nth now.
  seen <- new.env()
  record <- function(lag) {
    seen$lag <- c(seen$lag, lag)
    lag
  }
  model <- sim_model(
    visit = sim_process("transient", eta = 30, nu = 1),
    nth = sim_mark(
      init = function(N) rep(0, N),
      update = "visit",
      draw = function(N, lp) lp
    ),
    death = sim_process("terminal", eta = 0.01, nu = 1),
    effects = list(
      sim_effect(nth ~ visit(t), 1),
      sim_effect(
        death ~ record(ifelse(visit >= 3, nth - nth(event_time(visit, -3)), 2)),
        0
      )
    )
  )
  data <- simulate_events(model, n = 5, max_cens = 10, seed = 1)

  expect_gt(max(data[, .N, by = id]$N), 200)
  expect_equal(data$nth, data$visit)
  expect_in(seen$lag, 2)
})

test_that("simulate_events takes a per-individual max_cens", {
  # Vector: each individual ends follow-up at their own time, in every
  # sampler (Weibull, cumhaz, effects using t).
  ends <- rep(c(0.5, 1, 2), length.out = 300)
  models <- list(
    weibull = sim_model(death = sim_process("terminal", eta = 0.01, nu = 1)),
    cumhaz = sim_model(
      death = sim_process(
        "terminal",
        cumhaz = data.frame(time = c(1, 10), hazard = c(0.01, 0.1))
      )
    ),
    td = sim_model(
      death = sim_process("terminal", eta = 0.01, nu = 1),
      effects = list(sim_effect(death ~ t > 100, coef = 1))
    )
  )
  for (model in models) {
    data <- simulate_events(model, n = 300, max_cens = ends, seed = 1)
    expect_equal(nrow(data), 300)
    expect_true(all(data$time <= ends[data$id]))
    censored <- data$event == "max_cens"
    expect_equal(data$time[censored], ends[data$id[censored]])
    expect_gt(sum(censored), 250)
  }

  # Function of baseline covariates: staggered entry with a common calendar
  # end of study.
  model <- sim_model(
    entry = sim_covariate(function(N) runif(N, 2000, 2020)),
    censoring = sim_process("censoring", eta = 0.01, nu = 1),
    death = sim_process("terminal", eta = 0.05, nu = 1)
  )
  data <- simulate_events(
    model,
    n = 500,
    max_cens = function(entry) 2025 - entry,
    seed = 2
  )
  expect_true(all(data$time <= 2025 - data$entry + 1e-12))
  censored <- data$event == "max_cens"
  expect_equal(data$time[censored], 2025 - data$entry[censored])
  expect_gt(sum(censored), 100)

  # Same as passing the values as a vector.
  model_n <- sim_model(
    entry = sim_covariate(function(N) runif(N, 2000, 2020)),
    censoring = sim_process("censoring", eta = 0.01, nu = 1),
    death = sim_process("terminal", eta = 0.05, nu = 1)
  )
  entry <- withr::with_seed(2, runif(500, 2000, 2020))
  expect_equal(
    data,
    simulate_events(model_n, n = 500, max_cens = 2025 - entry, seed = 2)
  )

  # Validation.
  expect_error(
    simulate_events(model, n = 10, max_cens = c(1, 2)),
    "length 1 or n"
  )
  expect_error(
    simulate_events(model, n = 10, max_cens = c(1, rep(0, 9))),
    "positive"
  )
  expect_error(
    simulate_events(model, n = 10, max_cens = function(age) age),
    "age"
  )
  expect_error(
    simulate_events(model, n = 10, max_cens = function(entry) 1),
    "max_cens"
  )
})

test_that("sim_model rejects the reserved event labels as node names", {
  for (nm in c("event", "max_cens", "none")) {
    nodes <- list(
      sim_process("terminal", eta = 0.1, nu = 1),
      sim_process("transient", eta = 0.1, nu = 1)
    )
    names(nodes) <- c("death", nm)
    expect_error(do.call(sim_model, nodes), "reserved")
  }
})

test_that("simulate_events: an effect using t switches off between events", {
  # L0 raises the death hazard before t = 2 only. Everyone has a single
  # event, so the effect has to change within the risk interval.
  model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.5)),
    death = sim_process("terminal", eta = 0.2, nu = 1),
    effects = list(sim_effect(death ~ L0 * (t < 2), coef = 1))
  )
  data <- simulate_events(model, n = 6000, seed = 11)
  data_split <- format_interval_data(data, split_at = 2)

  fit <- coxph(
    Surv(tstart, tstop, event == "death") ~ L0:strata(t_group),
    data = data_split
  )
  ci <- confint(fit)
  expect_true(ci[1, 1] <= 1 & 1 <= ci[1, 2])
  expect_true(ci[2, 1] <= 0 & 0 <= ci[2, 2])
})

test_that("simulate_events: a smooth effect of t matches the analytic survival", {
  # Death hazard 0.1 * exp(0.3 t) (Gompertz). Censoring has a different
  # Weibull shape, so event times are solved by bisection.
  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.05, nu = 1.5),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(sim_effect(death ~ t, coef = 0.3))
  )
  data <- simulate_events(model, n = 5000, seed = 12)
  tt <- c(1, 3, 5)

  km_death <- survfit(Surv(time, event == "death") ~ 1, data = data)
  expect_equal(
    summary(km_death, times = tt)$surv,
    exp(-0.1 / 0.3 * (exp(0.3 * tt) - 1)),
    tolerance = 0.03
  )
  km_cens <- survfit(Surv(time, event == "censoring") ~ 1, data = data)
  expect_equal(
    summary(km_cens, times = tt)$surv,
    exp(-0.05 * tt^1.5),
    tolerance = 0.03
  )
})

test_that("simulate_events: effects using t respect max_cens", {
  model <- sim_model(
    death = sim_process("terminal", eta = 0.01, nu = 1),
    effects = list(sim_effect(death ~ t > 100, coef = 1))
  )
  data <- simulate_events(model, n = 200, max_cens = 1.234, seed = 13)

  expect_lte(max(data$time), 1.234)
  expect_in(data$event[data$time == 1.234], "max_cens")
  expect_gt(sum(data$event == "max_cens"), 150)
})

test_that("simulate_events: effects using t converge as time_step shrinks", {
  # With a single process and no covariates, the sampler's first draw is
  # runif(n), so each individual's exact event time is the inverse of the
  # cumulative hazard at -log(U) for the same seed: no Monte Carlo noise.
  n <- 2000
  eta <- 0.5
  v <- -log(withr::with_seed(14, stats::runif(n)))
  max_error <- function(formula, coef, exact, time_step) {
    model <- sim_model(
      death = sim_process("terminal", eta = eta, nu = 1),
      effects = list(sim_effect(formula, coef = coef))
    )
    data <- simulate_events(model, n = n, time_step = time_step, seed = 14)
    max(abs(data$time[order(data$id)] - exact(v)))
  }

  # Smooth in t: hazard eta * exp(b * t), error O(time_step^2).
  b <- 0.5
  smooth_exact <- function(v) log(1 + b * v / eta) / b
  smooth <- vapply(
    c(0.1, 0.01),
    function(h) max_error(death ~ t, b, smooth_exact, h),
    numeric(1)
  )
  expect_lt(smooth[2], 1e-4)
  expect_gt(smooth[1] / smooth[2], 50)

  # A jump in t at a time off the grid: hazard eta, then k * eta after c0.
  # The jump moves to a grid point at most time_step / 2 away, so the error
  # is O(time_step).
  c0 <- 1.234
  k <- 3
  jump_exact <- function(v) {
    ifelse(v < eta * c0, v / eta, c0 + (v - eta * c0) / (k * eta))
  }
  jump <- vapply(
    c(0.1, 0.01),
    function(h) max_error(death ~ t > 1.234, log(k), jump_exact, h),
    numeric(1)
  )
  expect_lt(jump[1], 0.1 / 2)
  expect_lt(jump[2], 0.01 / 2)
  expect_gt(jump[1] / jump[2], 5)
})

test_that("simulate_events validates time_step", {
  model <- sim_model(death = sim_process("terminal", eta = 0.1, nu = 1))
  expect_error(simulate_events(model, n = 5, time_step = 0), "positive")
  expect_error(simulate_events(model, n = 5, time_step = -1))
})

test_that("a cumhaz process follows its cumulative hazard curve", {
  cumhaz <- data.frame(time = c(0.5, 3, 6), hazard = c(0.5, 0.75, 2))
  true_cumhaz <- function(t) {
    stats::approx(c(0, cumhaz$time), c(0, cumhaz$hazard), xout = t)$y
  }
  model <- sim_model(death = sim_process("terminal", cumhaz = cumhaz))
  times <- c(0.25, 1, 5)

  data <- simulate_events(model, n = 20000, seed = 1)
  surv <- vapply(times, function(x) mean(data$time > x), numeric(1))
  expect_equal(surv, exp(-true_cumhaz(times)), tolerance = 0.02)

  # Follow-up ends where the curve does:
  expect_equal(max(data$time), 6)
  expect_in(data$time[data$event == "max_cens"], 6)
  expect_equal(mean(data$event == "max_cens"), exp(-2), tolerance = 0.05)
  shorter <- simulate_events(model, n = 100, max_cens = 2, seed = 1)
  expect_equal(max(shorter$time), 2)

  halved <- simulate_events(
    model,
    n = 20000,
    intervene = list(death = 0.5),
    seed = 1
  )
  surv <- vapply(times, function(x) mean(halved$time > x), numeric(1))
  expect_equal(surv, exp(-0.5 * true_cumhaz(times)), tolerance = 0.02)
})

test_that("a cumhaz process works with Weibull processes and time-varying effects", {
  cumhaz <- data.frame(time = c(0.5, 3, 6), hazard = c(0.5, 0.75, 2))
  model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.5)),
    censoring = sim_process("censoring", eta = 0.05, nu = 1),
    death = sim_process("terminal", cumhaz = cumhaz),
    effects = list(sim_effect(death ~ L0 * (t < 2), 1))
  )
  data <- simulate_events(model, n = 10000, seed = 1)
  data_split <- format_interval_data(data, split_at = 2)
  fit <- coxph(
    Surv(tstart, tstop, event == "death") ~ L0:strata(t_group),
    data = data_split
  )
  expect_equal(unname(coef(fit)), c(1, 0), tolerance = 0.15)
})

test_that("sim_process validates cumhaz", {
  expect_error(
    sim_process("terminal", eta = 1, cumhaz = data.frame(time = 1, hazard = 1)),
    "not both"
  )
  expect_error(
    sim_process("terminal", cumhaz = data.frame(time = c(2, 1), hazard = 1:2)),
    "increasing"
  )
  expect_error(
    sim_process("terminal", cumhaz = data.frame(time = 1:2, hazard = 2:1)),
    "non-decreasing"
  )
  expect_error(
    sim_process("terminal", cumhaz = data.frame(time = 0:1, hazard = c(1, 2))),
    "0 at time 0"
  )
  expect_error(
    sim_process("terminal", cumhaz = data.frame(time = 1:2, hazard = 0)),
    "positive"
  )
  proc <- sim_process("terminal", cumhaz = data.frame(time = 0:1, hazard = 0:1))
  expect_equal(proc$cumhaz, data.frame(time = 1, hazard = 1))
})

test_that("sim_model_from_fits reproduces a non-Weibull baseline hazard", {
  model <- sim_model(
    L0 = sim_covariate(function(N) rbinom(N, 1, 0.5)),
    censoring = sim_process("censoring", eta = 0.05, nu = 1),
    death = sim_process(
      "terminal",
      cumhaz = data.frame(time = c(0.5, 3, 6), hazard = c(0.5, 0.75, 2))
    ),
    effects = list(sim_effect(death ~ L0, 0.7))
  )
  observed <- simulate_events(model, n = 5000, seed = 1)
  fits <- list(
    censoring = coxph(Surv(time, event == "censoring") ~ L0, data = observed),
    death = coxph(Surv(time, event == "death") ~ L0, data = observed)
  )
  types <- c(censoring = "censoring", death = "terminal")

  refit <- sim_model_from_fits(fits, observed, types)
  expect_equal(summary(refit)$processes$baseline, c("cumhaz", "cumhaz"))

  simulated <- simulate_events(refit, n = 20000, seed = 2)
  probs <- c(0.25, 0.5, 0.75)
  expect_equal(
    unname(quantile(simulated$time, probs)),
    unname(quantile(observed$time, probs)),
    tolerance = 0.1
  )
  expect_lte(max(simulated$time), max(observed$time))
})

test_that("sim_model validates event_time() calls", {
  cens <- sim_process("censoring", eta = 0.1, nu = 1)
  op <- sim_process("transient", eta = 0.1, nu = 1, limit = 1)
  death <- sim_process("terminal", eta = 0.1, nu = 1)
  model_with <- function(formula) {
    sim_model(
      age = sim_covariate(function(N) rnorm(N)),
      censoring = cens,
      operation = op,
      death = death,
      effects = list(sim_effect(formula, 1))
    )
  }

  expect_s3_class(model_with(death ~ event_time(operation, 1) > 0), "sim_model")
  expect_s3_class(
    model_with(death ~ event_time(operation, -1) > 0),
    "sim_model"
  )
  expect_s3_class(
    model_with(death ~ event_time(k = 1, proc = operation)),
    "sim_model"
  )

  expect_error(
    model_with(death ~ event_time(operation, 2) > 0),
    "uses event_time\\(operation, 2\\), beyond the process's limit"
  )
  expect_error(model_with(death ~ event_time(operation, -2)), "beyond")
  expect_error(
    model_with(operation ~ event_time(death, 1)),
    "censoring/terminal"
  )
  expect_error(
    model_with(death ~ event_time(surgery, 1)),
    "not found in model: surgery"
  )
  expect_error(
    model_with(death ~ event_time(age, 1)),
    "non-process\\(es\\): age"
  )
  for (bad in list(
    death ~ event_time(operation, 0),
    death ~ event_time(operation, 1.5),
    death ~ event_time(operation, age),
    death ~ event_time(operation),
    death ~ event_time("operation", 1)
  )) {
    expect_error(model_with(bad), "must call event_time", info = format(bad))
  }
  expect_error(
    sim_model(
      event_time = sim_covariate(function(N) rnorm(N)),
      operation = op,
      death = death
    ),
    "reserved: event_time"
  )
})

test_that("simulate_events: event_time(proc, -k) is the k-th latest event", {
  # Visits are logged in a mark as their own visit count, so the mark's
  # value at the k-th latest visit is the count back then.
  model <- sim_model(
    nth = sim_mark(
      init = function(N) rep(0, N),
      update = "visit",
      draw = function(N, lp) lp
    ),
    visit = sim_process("transient", eta = 1, nu = 1, limit = 6),
    other = sim_process("transient", eta = 1, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(
      sim_effect(nth ~ visit(t), 1),
      sim_effect(
        other ~ (event_time(visit, -3) + 1000 * nth(event_time(visit, -3))),
        0
      )
    )
  )
  data <- simulate_events(
    model,
    n = 50,
    max_cens = 5,
    seed = 1
  )

  env <- .sim_effect_env(
    .sim_flatten_effects(
      c(model$effects, list(sim_effect(other ~ visit(t), 0)))
    ),
    covariates = list(nth = 0),
    event_counts = list(visit = 0, other = 0, death = 0),
    process_names = c("visit", "other", "death"),
    t = 4,
    history = .sim_history(
      time = matrix(c(1, 2, 3, 4), ncol = 1),
      type = matrix(c("visit", "other", "visit", "visit"), ncol = 1),
      n = 4,
      marks = list(nth = matrix(c(0, 1, 1, 2, 3), ncol = 1))
    )
  )
  expect_equal(eval(quote(event_time(visit, -1)), env), 4)
  expect_equal(eval(quote(event_time(visit, -3)), env), 1)
  expect_equal(eval(quote(event_time(visit, -4)), env), 0)
  expect_equal(eval(quote(nth(event_time(visit, -2))), env), 2)
  expect_equal(eval(quote(nth(2.5)), env), 1)
  expect_equal(eval(quote(visit(3.5)), env), 2)
  expect_equal(nrow(data[data$event == "visit" & data$nth != data$visit]), 0)
})

test_that("simulate_events: a mark's value at an event time", {
  # Death hazard depends on blood pressure at the operation, which later
  # visits redraw.
  model <- sim_model(
    bp = sim_mark(
      init = function(N) rnorm(N),
      update = c("operation", "visit"),
      draw = function(N) rnorm(N)
    ),
    operation = sim_process("transient", eta = 0.5, nu = 1, limit = 1),
    visit = sim_process("transient", eta = 1, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(
      sim_effect(death ~ operation * bp(event_time(operation, 1)), 1)
    )
  )
  data <- simulate_events(model, n = 3000, max_cens = 10, seed = 1)

  op <- data[data$event == "operation", c("id", "time", "bp")]
  base <- follow_up(data)
  tv <- tmerge(base, base, id = id, death = event(futime, death))
  tv <- tmerge(tv, op, id = id, bp_op = tdc(time, bp, 0))
  fit <- coxph(Surv(tstart, tstop, death) ~ bp_op, data = tv)
  expect_ci_covers(fit, 1)
})

test_that("simulate_events: a mark or process at a future time errors", {
  nodes <- list(
    visit = sim_process("transient", eta = 1, nu = 1),
    bp = sim_mark(
      init = function(N) rep(100, N),
      update = "visit",
      draw = function(N) rep(120, N)
    ),
    age = sim_covariate(function(N) rep(50, N)),
    death = sim_process("terminal", eta = 0.5, nu = 1)
  )
  with_effect <- function(effect) {
    do.call(sim_model, c(nodes, list(effects = list(effect))))
  }

  expect_error(
    simulate_events(with_effect(sim_effect(death ~ bp(1), 0)), n = 5),
    "bp\\(1\\) at time 0"
  )
  expect_error(
    simulate_events(with_effect(sim_effect(death ~ visit(t + 1), 0)), n = 5),
    "visit\\(s\\) with s later"
  )

  # Values that exist already, or can't change.
  for (effect in list(
    sim_effect(death ~ bp(0), 0),
    sim_effect(death ~ bp(t), 0),
    sim_effect(death ~ visit(event_time(visit, -1)), 0),
    sim_effect(death ~ age(1), 0)
  )) {
    expect_no_error(simulate_events(with_effect(effect), n = 5, seed = 1))
  }
})

test_that("simulate_events: pmin() gives the latest value until a fixed time", {
  seen <- new.env()
  record <- function(at_1) {
    seen$at_1 <- at_1
    at_1
  }
  model <- sim_model(
    visit = sim_process("transient", eta = 2, nu = 1),
    bp = sim_mark(
      init = function(N) rep(100, N),
      update = "visit",
      draw = function(N) rnorm(N, 130, 10)
    ),
    death = sim_process("terminal", eta = 0.3, nu = 1),
    effects = list(sim_effect(death ~ record(bp(pmin(t, 1))), 0))
  )
  data <- simulate_events(model, n = 1, seed = 3)

  at_1 <- if (any(data$time <= 1)) data$bp[max(which(data$time <= 1))] else 100
  expect_equal(unique(seen$at_1), at_1)
})

test_that("simulate_events: an effect on event_time() applies only after the event", {
  model <- sim_model(
    operation = sim_process("transient", eta = 0.5, nu = 1, limit = 1),
    death = sim_process("terminal", eta = 0.05, nu = 1),
    effects = list(sim_effect(death ~ event_time(operation, 1) > 0, coef = 3))
  )
  data <- simulate_events(model, n = 2000, seed = 1)
  op_time <- data[data$event == "operation", c("id", "time")]
  death_time <- data[data$event == "death", c("id", "time")]
  after <- merge(op_time, death_time, by = "id")
  # Death hazard is 0.05 before operation and 0.05 * exp(3) ~ 1 after it.
  expect_equal(
    mean(after$time.y - after$time.x),
    1 / (0.05 * exp(3)),
    tolerance = 0.1
  )
  expect_equal(nrow(after) / 2000, 0.5 / 0.55, tolerance = 0.05)
})

test_that("event_time() errors outside a sim_effect() formula", {
  expect_error(event_time(visit, 1), "only works inside a sim_effect")
})

test_that("sim_effect() splits top-level + into one term per coef", {
  effect <- sim_effect(death ~ age + relapse + (bmi + 1), coef = c(1, 2, 3))
  expect_s3_class(effect, "sim_effect")
  expect_equal(effect$to, "death")
  expect_equal(effect$terms, list(quote(age), quote(relapse), quote((bmi + 1))))
  expect_equal(effect$coef, c(1, 2, 3))
  expect_equal(
    vapply(.sim_flatten_effects(list(effect)), `[[`, "", "from"),
    c("age", "relapse", "(bmi + 1)")
  )

  expect_length(sim_effect(death ~ (age + relapse), coef = 1)$terms, 1)
  expect_equal(sim_effect(death ~ +age, coef = 1)$terms, list(quote(+age)))

  expect_error(
    sim_effect(death ~ age + relapse, coef = 1),
    "2 term\\(s\\) but 1 coef\\(s\\)\\. Wrap a sum in parentheses"
  )
  expect_error(sim_effect(death ~ age, coef = c(1, 2)), "1 term")
})

test_that("multi-term sim_effect()s act as their separate terms", {
  model <- sim_model(
    age = sim_covariate(function(N) rnorm(N)),
    bmi = sim_covariate(function(N) rnorm(N)),
    relapse = sim_process("transient", eta = 0.2, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(
      sim_effect(death ~ age + bmi + relapse, coef = c(0.5, -0.5, 1)),
      sim_effect(relapse ~ age, coef = 0.2)
    )
  )
  expect_equal(
    summary(model)$effects$from,
    c("age", "bmi", "relapse", "age")
  )
  expect_error(
    sim_model(
      age = sim_covariate(function(N) rnorm(N)),
      death = sim_process("terminal", eta = 0.1, nu = 1),
      effects = list(sim_effect(death ~ age + age, coef = c(1, 2)))
    ),
    "duplicate"
  )

  updated <- update(
    model,
    effects = list(sim_effect(death ~ age + relapse, coef = c(2, 3)))
  )
  expect_equal(summary(updated)$effects$coef, c(2, -0.5, 3, 0.2))

  dropped <- update(model, drop_effects = death ~ age + bmi)
  expect_equal(summary(dropped)$effects$from, c("relapse", "age"))
})

test_that("sim_effect() prints as one line", {
  expect_output(
    print(sim_effect(death ~ age + (relapse == 3) + log(bmi), c(0.5, 1, 2))),
    "<sim_effect> death ~ 0.5 * age + 1 * (relapse == 3) + 2 * log(bmi)",
    fixed = TRUE
  )
  expect_equal(
    format(sim_effect(death ~ t - event_time(visit, -1) < 1, coef = 2)),
    "death ~ 2 * (t - event_time(visit, -1) < 1)"
  )
  expect_equal(
    format(sim_effect(death ~ age + relapse, coef = c(-0.5, -1))),
    "death ~ -0.5 * age - 1 * relapse"
  )
})

test_that("nodes and models print as short summaries", {
  expect_output(
    print(sim_covariate(function(N) rnorm(N))),
    "<sim_covariate> function ?[(]N[)] rnorm[(]N[)]"
  )
  expect_output(
    print(sim_covariate(function(N, age) {
      rbinom(N, 1, plogis(-2 + 0.03 * age + 0.001 * age^2 - 0.5 * log(age)))
    })),
    "<sim_covariate> function(N, age) ...",
    fixed = TRUE
  )
  expect_output(
    print(sim_derived(function(w, h) w / h^2)),
    "<sim_derived> function ?[(]w, h[)]"
  )
  expect_output(
    print(sim_mark(
      init = function(N) rnorm(N),
      update = c("visit", "operation"),
      draw = function(N) rnorm(N)
    )),
    "<sim_mark> updated by visit, operation",
    fixed = TRUE
  )
  expect_output(
    print(sim_process("transient", eta = 0.1, nu = 1, limit = 3)),
    "<sim_process> transient (limit 3), Weibull(eta = 0.1, nu = 1)",
    fixed = TRUE
  )
  expect_output(
    print(sim_process(
      "terminal",
      cumhaz = data.frame(time = c(1, 10), hazard = c(0.1, 1))
    )),
    "<sim_process> terminal, cumhaz up to t = 10",
    fixed = TRUE
  )

  model <- sim_model(
    age = sim_covariate(function(N) rnorm(N)),
    relapse = sim_process("transient", eta = 0.2, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(sim_effect(death ~ age + relapse, coef = c(0.03, -1)))
  )
  expect_output(
    print(model),
    "2 effect(s):\n    death ~ 0.03 * age\n    death ~ -1 * relapse",
    fixed = TRUE
  )
})

test_that("sim_process rejects nu = 0", {
  expect_error(sim_process("terminal", eta = 1, nu = 0), "nu must be positive")
})

test_that("simulate_events errors when follow-up can never end", {
  model <- sim_model(
    censoring = sim_process("censoring", eta = 0.1, nu = 1),
    death = sim_process("terminal", eta = 0, nu = 1)
  )
  expect_error(simulate_events(model, n = 5, cens = 0), "Follow-up never ends")
  expect_error(
    simulate_events(model, n = 5, intervene = list(censoring = 0)),
    "Follow-up never ends"
  )
  # Fine with censoring on, or a finite max_cens.
  expect_no_error(simulate_events(model, n = 5, seed = 1))
  data <- simulate_events(model, n = 5, cens = 0, max_cens = 2, seed = 1)
  expect_true(all(data$event == "max_cens"))
})

test_that("sim_model_from_fits builds effects from marks", {
  withr::local_seed(1405)
  # n counts relapses up to 2, from a start of S0.
  counter <- function() {
    sim_mark(
      init = function(N, S0) S0,
      update = "relapse",
      draw = function(value) pmin(value + 1, 2)
    )
  }
  observed_model <- sim_model(
    L0 = sim_covariate(function(N) runif(N)),
    S0 = sim_covariate(function(N) rbinom(N, 1, 0.3)),
    n = counter(),
    censoring = sim_process("censoring", eta = 0.1, nu = 1),
    relapse = sim_process("transient", eta = 0.5, nu = 1),
    death = sim_process("terminal", eta = 0.1, nu = 1),
    effects = list(
      sim_effect(death ~ n, coef = 0.8),
      sim_effect(relapse ~ L0, coef = 0.5)
    )
  )
  observed <- format_interval_data(
    simulate_events(observed_model, n = 2000),
    mark_cols = "n"
  )
  fit <- function(event) {
    coxph(
      as.formula(paste0(
        "Surv(tstart, tstop, event == '",
        event,
        "') ~ L0 + n"
      )),
      data = observed
    )
  }
  fits <- list(
    censoring = fit("censoring"),
    relapse = fit("relapse"),
    death = fit("death")
  )
  types <- c(censoring = "censoring", relapse = "transient", death = "terminal")

  model <- sim_model_from_fits(
    fits,
    observed,
    types,
    marks = list(n = counter())
  )
  expect_true("S0" %in% names(model$covariates))
  expect_s3_class(model$covariates$n, "sim_mark")
  death_n <- Filter(
    function(effect) {
      effect$to == "death" && effect$from == "n"
    },
    model$effects
  )
  expect_length(death_n, 1)
  expect_equal(death_n[[1]]$coef, unname(coef(fits$death)["n"]))

  simulated <- simulate_events(model, n = 500)
  expect_equal(simulated$n, pmin(simulated$S0 + simulated$relapse, 2))
  expect_error(
    sim_model_from_fits(fits, observed, types, marks = list(death = counter())),
    "name of a process"
  )
})

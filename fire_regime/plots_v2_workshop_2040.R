# Workshop slides (16:8): mean annual burned proportion in the park, modern vs 2040-2049, without
# and with the Comarca andina reference line (and its factor over the modern mean).
#
# Reads: regime_runs/<run>/figures_es/{burn_prob_means.csv (plots_v2.R),
#   burn_prob_reference_lines.csv}
# Writes: regime_runs/<run>/figures_es/burn_prob_mean_comparison_2040{,_comarca}_16x8.{png,pdf}
# Runtime: seconds.

library(tidyverse)
library(viridis)

run_name <- Sys.getenv("REGIME_NAME", "workshop_shift-1.05")
out_dir <- file.path("files", "fire_regime_simulation_v2", "regime_runs", run_name, "figures_es")

sc_levels <- c("Moderno", "SSP1-2.6", "SSP2-4.5", "SSP3-7.0", "SSP5-8.5")
summ <- read_csv(file.path(out_dir, "burn_prob_means.csv"), show_col_types = FALSE) |>
  filter(period %in% c("1999-2022", "2040-2049")) |>
  mutate(scenario = factor(scenario, levels = sc_levels), period = factor(period))
refs <- read_csv(file.path(out_dir, "burn_prob_reference_lines.csv"), show_col_types = FALSE)
comarca <- refs$valor[refs$region == "Comarca andina"]
modern <- summ$mean[summ$scenario == "Moderno"]

dec <- function(x, d = 1) sub(".", ",", sprintf(paste0("%.", d, "f"), x), fixed = TRUE)
fac_lab <- function(f) ifelse(f >= 10, sprintf("×%.0f", f), paste0("×", dec(f)))
ref_lab <- sprintf("Comarca andina (%s)", fac_lab(comarca / modern))
summ <- summ |> mutate(lab = ifelse(scenario == "Moderno", NA, fac_lab(fac)))

ww <- 0.95
dodge <- position_dodge2(width = ww, preserve = "single")
p <- ggplot(summ, aes(period, mean, ymin = lower, ymax = upper, color = scenario,
                      fill = scenario)) +
  geom_bar(stat = "identity", position = dodge, linewidth = 0.3, alpha = 0.6, width = ww) +
  geom_linerange(position = dodge, linewidth = 0.6, show.legend = FALSE) +
  geom_text(aes(y = upper, label = lab), position = position_dodge2(width = ww),
            vjust = -0.6, size = 5.5, color = "gray20", show.legend = FALSE, na.rm = TRUE) +
  scale_color_viridis(option = "C", discrete = TRUE, end = 0.8, drop = FALSE,
                      name = "Escenario\nclimático") +
  scale_fill_viridis(option = "C", discrete = TRUE, end = 0.8, alpha = 0.5, drop = FALSE,
                     name = "Escenario\nclimático") +
  scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.2),
                     labels = function(x) ifelse(x == 0, "0", dec(x)), expand = expansion(c(0, 0.02))) +
  coord_cartesian(clip = "off") +
  labs(x = "Período", y = "Proporción quemada anual (%)") +
  theme_classic(base_size = 20) +
  theme(axis.line = element_line(linewidth = 0.5),
        panel.grid.major.y = element_line(linewidth = 0.4, color = "gray80"),
        axis.text = element_text(size = 18, color = "black"),
        plot.margin = margin(15, 15, 10, 10),
        legend.box.margin = margin(0, 0, 0, 10))

# same y scale in both, so the two slides line up
p_ref <- p +
  geom_hline(yintercept = comarca, linetype = "dashed", linewidth = 0.6, color = "gray15") +
  annotate("text", x = 0.55, y = comarca, label = ref_lab, hjust = 0, vjust = -0.5,
           size = 6, color = "gray15")
figs <- list(burn_prob_mean_comparison_2040_16x8 = p,
             burn_prob_mean_comparison_2040_comarca_16x8 = p_ref)
for(nm in names(figs)) for(ext in c("png", "pdf"))
  ggsave(file.path(out_dir, paste0(nm, ".", ext)), figs[[nm]],
         width = 10, height = 5, units = "in", dpi = 400, bg = "white",
         device = if(ext == "pdf") cairo_pdf else "png")

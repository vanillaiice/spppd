-- Separable CMA-ES (Ros & Hansen 2008): CMA-ES with a diagonal covariance,
-- which suits a dozen loosely tied numbers, as the AI tuner has
-- (tests/ai_arena.lua). Minimises `f` over the unit box [0, 1]^n.
--
--   best, bestF = sepCMA(x0, sigma, generations, f, rng, report)
--
-- `f(xs, generation)` scores every candidate of a generation at once (lower is
-- better), so they can all race at the same time. `rng` is a LÖVE generator.
local floor, max, min, sqrt, exp, log = math.floor, math.max, math.min, math.sqrt, math.exp, math.log

return function(x0, sigma, generations, f, rng, report)
  local n = #x0
  local lambda = 4 + floor(3 * log(n))
  local mu = floor(lambda / 2)
  local w, wsum = {}, 0
  for i = 1, mu do w[i] = log(mu + 0.5) - log(i); wsum = wsum + w[i] end
  local w2 = 0
  for i = 1, mu do w[i] = w[i] / wsum; w2 = w2 + w[i] ^ 2 end
  local mueff = 1 / w2
  local cs = (mueff + 2) / (n + mueff + 5)
  local ds = 1 + 2 * max(0, sqrt((mueff - 1) / (n + 1)) - 1) + cs
  local cc = (4 + mueff / n) / (n + 4 + 2 * mueff / n)
  local c1 = 2 / ((n + 1.3) ^ 2 + mueff) * (n + 2) / 3
  local cmu = min(1 - c1, 2 * (mueff - 2 + 1 / mueff) / ((n + 2) ^ 2 + mueff) * (n + 2) / 3)
  local chiN = sqrt(n) * (1 - 1 / (4 * n) + 1 / (21 * n * n))
  local m, C, ps, pc = {}, {}, {}, {}
  for i = 1, n do m[i], C[i], ps[i], pc[i] = x0[i], 1, 0, 0 end
  local best, bestF = nil, math.huge
  for gen = 1, generations do
    local zs, xs = {}, {}
    for k = 1, lambda do
      local z, x = {}, {}
      for i = 1, n do
        z[i] = rng:randomNormal()
        x[i] = max(0, min(1, m[i] + sigma * sqrt(C[i]) * z[i]))
      end
      zs[k], xs[k] = z, x
    end
    local fs = f(xs, gen)
    local order = {}
    for k = 1, lambda do order[k] = k end
    table.sort(order, function(a, b) return fs[a] < fs[b] end)
    if fs[order[1]] < bestF then bestF, best = fs[order[1]], xs[order[1]] end
    -- The mean moves to the best half, weighted.
    local zw = {}
    for i = 1, n do
      local mi, zi = 0, 0
      for r = 1, mu do
        local k = order[r]
        mi, zi = mi + w[r] * xs[k][i], zi + w[r] * zs[k][i]
      end
      m[i], zw[i] = mi, zi
    end
    local psNorm = 0
    for i = 1, n do
      ps[i] = (1 - cs) * ps[i] + sqrt(cs * (2 - cs) * mueff) * zw[i]
      psNorm = psNorm + ps[i] ^ 2
    end
    psNorm = sqrt(psNorm)
    local hs = psNorm / sqrt(1 - (1 - cs) ^ (2 * gen)) / chiN < 1.4 + 2 / (n + 1) and 1 or 0
    for i = 1, n do
      pc[i] = (1 - cc) * pc[i] + hs * sqrt(cc * (2 - cc) * mueff) * sqrt(C[i]) * zw[i]
      local rankMu = 0
      for r = 1, mu do rankMu = rankMu + w[r] * C[i] * zs[order[r]][i] ^ 2 end
      C[i] = (1 - c1 - cmu) * C[i] + c1 * (pc[i] ^ 2 + (1 - hs) * cc * (2 - cc) * C[i]) + cmu * rankMu
    end
    sigma = sigma * exp((cs / ds) * (psNorm / chiN - 1))
    if report then report(gen, fs[order[1]], xs[order[1]], bestF, sigma) end
  end
  return best, bestF
end

-- The thread src/race_log.lua starts: squeezing a log's text and appending it to
-- the file can stall for seconds on a busy disk, so it's done here, where waiting
-- doesn't stop the race. Jobs, in the order they're sent:
--   { op = "write", path, text }  compress text as a frame and append it
--   { op = "close", path, drop }  the log is done: delete it when drop
--   { op = "sync", n }            answer { op = "sync", n } once all before it are done
--   { op = "quit" }               stop
-- Answers { op = "closed", path, kept } after a close. A failed write stops that
-- log's later writes, so a frame is never left out of the middle.
require("love.filesystem")
require("love.data")

local jobs, answers = ...
local broken = {}

while true do
  local job = jobs:demand()
  if job.op == "quit" then break end
  if job.op == "write" then
    if not broken[job.path] then
      local packed = love.data.compress("string", "zlib", job.text)
      local ok = love.filesystem.append(job.path, love.data.pack("string", "<I4", #packed) .. packed)
      if not ok then broken[job.path] = true end
    end
  elseif job.op == "close" then
    -- A log a write failed on keeps its whole frames, which still read.
    local kept = not job.drop
    if job.drop then love.filesystem.remove(job.path) end
    broken[job.path] = nil
    answers:push({ op = "closed", path = job.path, kept = kept })
  elseif job.op == "sync" then
    answers:push({ op = "sync", n = job.n })
  end
end
answers:push({ op = "quit" })

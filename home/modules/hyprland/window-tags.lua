-- Rule-applied tags carry a "*" suffix, hl.dsp.window.tag ones none.
function window_has_tag(w, tag)
    if type(w.tags) ~= "table" then return false end
    for _, t in pairs(w.tags) do
        if t == tag or t == tag .. "*" then return true end
    end
    return false
end

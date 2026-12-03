// family.ms — one schema line for a family of predicates.
//
// A hidden chain's CPT is cells a state names: has-log-transition-to-0, -to-1 and so on, one
// predicate per destination state, because a two-field fact cannot name a cell by two keys. A
// schema that listed each of them would grow with the state count, and a state left out is
// silent - a predicate the file does not name takes any number of values at one moment, so a
// corrected cell would stand beside the one it corrects and the fold would add both.
//
// A line whose name ends in '*' declares the family instead:
//
//   has-log-transition-to-*(number, unique(number))
//
// It means every predicate whose name begins with what stands before the star and goes on: the
// line above types has-log-transition-to-0 through -to-5 and anything else under that prefix, and
// a predicate with a line of its own keeps that line, since the narrower declaration is the one
// written for it. The star stands where a section of each covered name begins, so the prefix with
// a section on its end is the name the line is held to; only its last character says the line is
// a family.
//
// The map is the schema file's own - {predicate: [field type, field type]} - so this module reads
// it rather than a copy, and the solver and the reader share one answer about what a predicate's
// fields are.

isFamily = function(pattern)
	"Says whether a schema line's name declares a family, which is a '*' at its end."
	if not (pattern isa string) then return false
	return pattern[-1:] == "*"
end function

shape = function(pattern)
	"Says what is wrong with a family name's star, or null when the line is not a family or the star ends a prefix."
	if not isFamily(pattern) then return null
	if pattern.len < 2 then return "a family names a prefix before its '*'"
	// One star, at the end: a star inside the prefix would leave two ways to read the line.
	if pattern[:-1].indexOf("*") != null then return "a family's '*' ends its name"
	return null
end function

matches = function(pattern, predicate)
	"Says whether a family line covers a predicate: the same name starts it, and something follows."
	if not isFamily(pattern) then return false
	if not (predicate isa string) then return false
	prefix = pattern[:-1]
	return predicate.len > prefix.len and predicate[:prefix.len] == prefix
end function

fieldTypes = function(types, predicate)
	"The field types a schema gives one predicate: its own line, or the narrowest family line covering it; null when the file says nothing about it."
	if types == null then return null
	if not (predicate isa string) then return null
	if types.hasIndex(predicate) then return types[predicate]
	narrowest = null
	for pattern in types.indexes
		if not matches(pattern, predicate) then continue
		// Two families can cover one predicate, so the longest prefix is the one written for it.
		if narrowest == null or pattern.len > narrowest.len then narrowest = pattern
	end for
	if narrowest == null then return null
	return types[narrowest]
end function

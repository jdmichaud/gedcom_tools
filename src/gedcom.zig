// reference:
//  - wikipedia: https://en.wikipedia.org/wiki/GEDCOM
//  - specifications: https://gedcom.io/specifications/FamilySearchGEDCOMv7.html
// zig run gedcom.zig -- sample.ged
const std = @import("std");

const GedcomEntry = struct {
    const TagType = enum(u16) {
        HEAD,
        TRLR,
        INDI,
        FAM,
        NAME,
        SEX,
        FAMC,
        FAMS,
        SUBM,
        HUSB,
        WIFE,
        CHIL,
        BIRT,
        DEAT,
        DATE,
        PLAC,
        UNKNOWN,
    };
    const Tag = struct {
        ty: TagType,
        value: []const u8,

        pub fn fromString(value: []const u8) Tag {
            return Tag{
                .ty = std.meta.stringToEnum(TagType, value) orelse TagType.UNKNOWN,
                .value = value,
            };
        }
    };

    level_number: u16,
    ref: ?[]const u8,
    tag: Tag,
    value: ?[]const u8,
};

const Family = struct {
  const Reference = []const u8;

  ref: ?Reference,
  husband: ?Individual.Reference,
  wife: ?Individual.Reference,
  children: ?std.ArrayList(Individual.Reference),
  submitter: ?Submitter.Reference,

  const Self = Family;
  fn deinit(self: *Self) void {
    if (self.children) |children| children.deinit();
  }

  pub fn jsonStringify(self: @This(), jws: anytype) !void {
      try jws.beginObject();
      try jws.objectField("ref");
      try jws.write(self.ref);
      try jws.objectField("husband");
      try jws.write(self.husband);
      try jws.objectField("wife");
      try jws.write(self.wife);
      try jws.objectField("children");
      if (self.children) |children|  {
        try jws.write(children.items);
      } else {
        try jws.write("null");
      }
      try jws.objectField("submitter");
      try jws.write(self.submitter);
      try jws.endObject();
  }
};

const Individual = struct {
  const Reference = []const u8;
  const Sex = enum {
    M, // Male
    F, // Female
    X, // Does not fit the typical definition of only Male or only Female
    U, // Cannot be determined from available sources
  };
  const Pedigree = enum {
    adopted, // Adoptive parents
    birth,   // Family structure at time of birth
    foster,  // The child was included in a foster or guardian family
    sealing, // The child was sealed to parents other than birth parents
    other,   // A value not listed here; should have a PHRASE substructure
  };
  const EventDetail = struct {
    date: ?[]const u8 = null, // DATE <DateValue>
    place: ?[]const u8 = null,
  };

  ref: ?Reference,
  name: ?[]const u8,
  sex: ?Sex,
  birth_date: ?EventDetail,
  death_date: ?EventDetail,
  family_as_child: ?Family.Reference,
  family_as_spouse: ?Family.Reference,
  pedigree: ?Pedigree,
  pedigree_info: ?[]const u8,
  submitter: ?Submitter.Reference,
};

const Submitter = struct {
  const Reference = []const u8;

  ref: ?Reference,
  name: []const u8,
};

pub const FamilyTree = struct {
  families: std.ArrayList(Family),
  family_references: std.StringArrayHashMap(usize),
  individuals: std.ArrayList(Individual),
  individual_references: std.StringArrayHashMap(usize),
  submitters: std.ArrayList(Submitter),
  submitter_references: std.StringArrayHashMap(usize),

  const Self = FamilyTree;
  pub fn init(allocator: std.mem.Allocator) Self {
    return Self{
      .families = std.ArrayList(Family).init(allocator),
      .individuals = std.ArrayList(Individual).init(allocator),
      .submitters = std.ArrayList(Submitter).init(allocator),
      .family_references = std.StringArrayHashMap(usize).init(allocator),
      .individual_references = std.StringArrayHashMap(usize).init(allocator),
      .submitter_references = std.StringArrayHashMap(usize).init(allocator),
    };
  }

  pub fn deinit(self: *Self) void {
    for (self.families.items) |*family| {
      family.deinit();
    }
    self.families.deinit();
    self.individuals.deinit();
    self.submitters.deinit();
    self.family_references.deinit();
    self.individual_references.deinit();
    self.submitter_references.deinit();
  }

  pub fn jsonStringify(self: @This(), jws: anytype) !void {
      try jws.beginObject();
      try jws.objectField("families");
      try jws.write(self.families.items);
      try jws.objectField("individuals");
      try jws.write(self.individuals.items);
      try jws.objectField("submitters");
      try jws.write(self.submitters.items);
      try jws.endObject();
  }
};

pub const ParseDiagnostic = struct {
  const ErrorType = error {
    IncompleteLine,
  };
  const Error = struct {
    line: usize,
    column: usize,
    error_type: ErrorType,
  };

  err: ?Error,

  pub fn setError(self: *ParseDiagnostic, line: usize, column: usize, error_type: ErrorType) void {
    self.err = .{
      .line = line,
      .column = column,
      .error_type = error_type,
    };
  }
};

pub fn parseGedcom(allocator: std.mem.Allocator, buffer: []const u8, diagnostic: *ParseDiagnostic) ![]const GedcomEntry {
    var entries = std.ArrayList(GedcomEntry).init(allocator);
    errdefer entries.deinit();
    var line_it = std.mem.splitAny(u8, buffer, "\r\n");
    var line_no: usize = 0;
    while (line_it.next()) |line| {
      line_no += 1;
      if (line.len == 0) {
        continue;
      }

      var item_it = std.mem.splitAny(u8, line, " \t");

      if (item_it.next()) |level_number_str| {
        const level_number = try std.fmt.parseInt(@FieldType(GedcomEntry, "level_number"), level_number_str, 10);
        var ref: ?[]const u8 = null;
        var item = item_it.next() orelse {
          diagnostic.setError(line_no, 0, error.IncompleteLine);
          return error.IncompleteLine;
        };
        if (item[0] == '@') {
          ref = item;
          item = item_it.next() orelse {
            diagnostic.setError(line_no, 0, error.IncompleteLine);
            return error.IncompleteLine;
          };
        }
        const tag = item;
        const value = item_it.rest();

        try entries.append(GedcomEntry {
          .level_number = level_number,
          .ref = ref,
          .tag = GedcomEntry.Tag.fromString(tag),
          .value = if (value.len != 0) value else null,
        });
      }
    }
    return entries.toOwnedSlice();
}

fn stringToEnumOrNull(comptime T: type, value: ?[]const u8) ?T {
  return if (value) |sex_non_null|
    std.meta.stringToEnum(Individual.Sex, sex_non_null)
  else
    null;
}

fn extractReference(ref: ?[]const u8) ?[]const u8 {
  if (ref) |ref_non_null| {
    return ref_non_null[1..ref_non_null.len - 1];
  }
  return null;
}

fn extractReferenceNonNull(ref: ?[]const u8) ![]const u8 {
  if (extractReference(ref)) |ref_non_null| {
    return ref_non_null;
  }
  return error.InvalidReference;
}

fn parseIndividualEventDetail(entries: []const GedcomEntry, event_detail: *Individual.EventDetail) !usize {
  const start_level = entries[0].level_number;

  var i: usize = 0;
  while (i < entries.len) {
    const entry = entries[i];

    // We reached the starting level, so the record is finished
    if (i > 0 and entry.level_number <= start_level) {
      break;
    }

    switch (entry.tag.ty) {
      .DATE => event_detail.date = entry.value,
      .PLAC => event_detail.place = entry.value,
      else => {}, // ignored
    }

    i += 1;
  }

  return i;
}

fn createIndividual(entries: []const GedcomEntry, family_tree: *FamilyTree,
  submitter_reference: ?Submitter.Reference) !usize {
  const start_level = entries[0].level_number;
  const ref = entries[0].ref;
  var name: ?[]const u8 = null;
  var sex: ?Individual.Sex = null;
  var family_as_spouse: ?Family.Reference = null;
  var family_as_child: ?Family.Reference = null;
  const pedigree = null;
  const pedigree_info = null;
  var submitter = submitter_reference;
  var birth_date: ?Individual.EventDetail = null;
  var death_date: ?Individual.EventDetail = null;

  var i: usize = 1;
  while (i < entries.len) {
    const entry = entries[i];

    // We reached the starting level, so the record is finished
    if (entry.level_number <= start_level) {
      break;
    }

    switch (entry.tag.ty) {
      .NAME => name = entry.value,
      .SEX => sex = stringToEnumOrNull(Individual.Sex, entry.value),
      .FAMS => family_as_spouse = try extractReferenceNonNull(entry.value),
      .FAMC => family_as_child = try extractReferenceNonNull(entry.value),
      .SUBM => submitter = try extractReferenceNonNull(entry.value),
      .BIRT => {
        var event_detail = Individual.EventDetail{};
        i += try parseIndividualEventDetail(entries[i..], &event_detail) - 1;
        birth_date = event_detail;
      },
      .DEAT => {
        var event_detail = Individual.EventDetail{};
        i += try parseIndividualEventDetail(entries[i..], &event_detail) - 1;
        death_date = event_detail;
      },
      else => {}, // ignored
    }

    i += 1;
  }

  try family_tree.individuals.append(Individual{
    .ref = ref,
    .name = name,
    .sex = sex,
    .birth_date = birth_date,
    .death_date  = death_date,
    .family_as_child = family_as_child,
    .family_as_spouse = family_as_spouse,
    .pedigree = pedigree,
    .pedigree_info = pedigree_info,
    .submitter = submitter,
  });

  if (ref) |non_null_ref| {
    try family_tree.individual_references.put(non_null_ref, family_tree.individuals.items.len - 1);
  }

  return i;
}

fn createFamily(allocator: std.mem.Allocator, entries: []const GedcomEntry,
  family_tree: *FamilyTree, submitter_reference: ?Submitter.Reference) !usize {
  const start_level = entries[0].level_number;
  const ref = entries[0].ref;
  var husband: ?Individual.Reference = null;
  var wife: ?Individual.Reference = null;
  var children = std.ArrayList(Individual.Reference).init(allocator);
  errdefer children.deinit();
  var submitter = submitter_reference;

  var i: usize = 1;
  while (i < entries.len) {
    const entry = entries[i];

    // We reached the starting level, so the record is finished
    if (entry.level_number <= start_level) {
      break;
    }

    switch (entry.tag.ty) {
      .HUSB => husband = try extractReferenceNonNull(entry.value),
      .WIFE => wife = try extractReferenceNonNull(entry.value),
      .CHIL => try children.append(try extractReferenceNonNull(entry.value)),
      .SUBM => submitter = try extractReferenceNonNull(entry.value),
      else => {}, // ignored
    }

    i += 1;
  }

  try family_tree.families.append(Family{
    .ref = ref,
    .husband = husband,
    .wife = wife,
    .children = children,
    .submitter = submitter,
  });

  if (ref) |non_null_ref| {
    try family_tree.family_references.put(non_null_ref, family_tree.families.items.len - 1);
  }

  return i;
}

fn createSubmitter(entries: []const GedcomEntry, family_tree: *FamilyTree) !usize {
  const start_level = entries[0].level_number;
  const ref = entries[0].ref;
  var name: ?[]const u8 = null;

  var i: usize = 1;
  while (i < entries.len) {
    const entry = entries[i];

    // We reached the starting level, so the record is finished
    if (entry.level_number <= start_level) {
      break;
    }

    switch (entry.tag.ty) {
      .NAME => name = entry.value,
      else => {}, // ignored
    }

    i += 1;
  }

  if (name == null) {
    return error.MissingSubmitterName;
  }

  try family_tree.submitters.append(Submitter{
    .ref = extractReference(ref),
    .name = name.?,
  });

  if (ref) |non_null_ref| {
    try family_tree.submitter_references.put(non_null_ref, family_tree.submitters.items.len - 1);
  }

  return i;
}

pub fn compileFamilyTree(allocator: std.mem.Allocator, entries: []const GedcomEntry) !FamilyTree {
    var family_tree = FamilyTree.init(allocator);
    errdefer family_tree.deinit();
    var submitter_reference: ?Submitter.Reference = null;

    var i: usize = 0;
    while (i < entries.len) {
      const entry = entries[i];
      switch (entry.tag.ty) {
        .INDI => i += try createIndividual(entries[i..], &family_tree, submitter_reference),
        .FAM => i += try createFamily(allocator, entries[i..], &family_tree, submitter_reference),
        .HEAD => i += 1,
        .TRLR => i += 1,
        .SUBM => {
          if (entry.level_number == 1) {
            // We are in the header, this is the reference to the general/default
            // submitter of this file
            submitter_reference = try extractReferenceNonNull(entry.value);
            i += 1;
          } else if (entry.level_number == 0) {
            // This is a regular top level submitter record
            i += try createSubmitter(entries[i..], &family_tree);
          } else {
            i += 1;
          }
        },
        else => { i += 1; }, // ignore for now
      }
    }

    return family_tree;
}

const {
  GraphQLObjectType,
  GraphQLNonNull,
  GraphQLID,
  GraphQLString,
  GraphQLList,
} = require("graphql");

const TagType = new GraphQLObjectType({
  name: "Tag",
  fields: () => {
    const BookType = require("./book");

    return {
      id: { type: new GraphQLNonNull(GraphQLID) },
      name: { type: new GraphQLNonNull(GraphQLString) },
      books: {
        type: new GraphQLList(BookType),
        resolve: (tag, args, context) => tag.getBooks(context.dataloader),
      },
    };
  },
});

module.exports = TagType;

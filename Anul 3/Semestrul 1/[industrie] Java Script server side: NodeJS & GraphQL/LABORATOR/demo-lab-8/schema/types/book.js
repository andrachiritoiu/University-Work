const {
  GraphQLObjectType,
  GraphQLNonNull,
  GraphQLID,
  GraphQLString,
  GraphQLInt,
  GraphQLList,
} = require("graphql");

const AuthorType = require("./author");
const GenreEnum = require("../enums/genre");
const TagType = require("./tag");
const PublicationInterface = require("../interfaces/publication");

const BookType = new GraphQLObjectType({
  name: "Book",
  interfaces: [PublicationInterface],
  fields: {
    id: { type: new GraphQLNonNull(GraphQLID) },
    title: { type: new GraphQLNonNull(GraphQLString) },
    authorId: {
      type: new GraphQLNonNull(GraphQLID),
      resolve: (book) => book.AuthorId,
    },
    author: {
      type: new GraphQLNonNull(AuthorType),
      resolve: (book, args, context) => book.getAuthor(context.dataloader),
    },
    year: { type: GraphQLInt },
    genre: { type: GenreEnum },
    tags: {
      type: new GraphQLList(TagType),
      resolve: (book, args, context) => book.getTags(context.dataloader),
    },
    summary: {
      type: GraphQLString,
      resolve: async (book, args, context) => {
        const author = await book.getAuthor(context.dataloader);
        return `${book.title} by ${author.name}`;
      },
    },
  },
});

module.exports = BookType;

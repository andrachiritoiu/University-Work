const {
  GraphQLObjectType,
  GraphQLNonNull,
  GraphQLString,
  GraphQLError,
  GraphQLID,
} = require("graphql");
const jwt = require("jsonwebtoken");
const bcrypt = require("bcrypt");
const { User, Author, Tag, Book } = require("../models");
const { JWT_SECRET, requireUser } = require("../middleware/auth");
const BookType = require("./types/book");
const CreateBookInput = require("./inputs/create-book-input");

const MutationType = new GraphQLObjectType({
  name: "Mutations",
  fields: {
    login: {
      type: GraphQLString,
      args: {
        username: { type: new GraphQLNonNull(GraphQLString) },
        password: { type: new GraphQLNonNull(GraphQLString) },
      },
      resolve: async (_, args) => {
        const user = await User.findOne({
          where: { username: args.username },
        });

        if (!user || !(await bcrypt.compare(args.password, user.password))) {
          throw new GraphQLError("Invalid username or password!");
        }

        return jwt.sign(
          { id: user.id, username: user.username, role: user.role },
          JWT_SECRET,
          {
            expiresIn: "1h",
          },
        );
      },
    },
    createBook: {
      type: BookType,
      args: { input: { type: new GraphQLNonNull(CreateBookInput) } },
      resolve: async (parent, args, context) => {
        requireUser(context);

        const { title, authorId, year, genre } = args.input;

        const author = await Author.findByPk(authorId);
        if (!author) {
          throw new GraphQLError(`Author with id ${authorId} does not exist!`);
        }

        // createBook comes from Author.hasMany(Book): it also sets AuthorId
        return author.createBook({ title, year, genre });
      },
    },
    tagBook: {
      type: BookType,
      args: {
        bookId: { type: new GraphQLNonNull(GraphQLID) },
        tag: { type: new GraphQLNonNull(GraphQLString) },
      },
      resolve: async (parent, args, context) => {
        requireUser(context);

        const book = await Book.findByPk(args.bookId);
        if (!book) {
          throw new GraphQLError(`Book with id ${args.bookId} does not exist!`);
        }

        // findOrCreate returns an array [instance, created]
        const [tag] = await Tag.findOrCreate({
          where: { name: args.tag },
        });

        await book.addTag(tag);
        return book;
      },
    },
  },
});

module.exports = MutationType;

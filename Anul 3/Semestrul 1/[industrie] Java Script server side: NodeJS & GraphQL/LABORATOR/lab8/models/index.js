const sequelize = require('../database');
const User = require('./User');
const Post = require('./Post');

/* E3 - Define Model Associations
 * Set up the following relationships:
 * - A User has many Posts (one-to-many relationship)
 *   - Use foreignKey: 'userId'
 *   - Use alias 'posts'
 * - A Post belongs to a User (many-to-one relationship)
 *   - Use foreignKey: 'userId'
 *   - Use alias 'author'
 *
 */

// Define associations
User.hasMany(Post, { foreignKey: 'userId', as: 'posts' });
Post.belongsTo(User, { foreignKey: 'userId', as: 'author' });


module.exports = {
  sequelize,
  User,
  Post,
};

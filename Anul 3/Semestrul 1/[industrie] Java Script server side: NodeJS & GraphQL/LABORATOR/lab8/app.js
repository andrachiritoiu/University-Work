const { Op } = require('sequelize');
const { User, Post } = require('./models');

/* SEQUELIZE QUERY EXERCISES
 *
 * Complete exercises E1-E3 in the models/ folder first!
 *
 * This file contains query exercises for Sequelize ORM.
 * Models and relationships are defined in models/User.js, models/Post.js, and models/index.js
 *
 * SOLUTION BELOW - Students should implement above this line
 * ================================================================
 */

/* E4 - Find First User
 * Write a function that finds and returns the first user in the database.
 * Use Sequelize's findOne() method without any conditions.
 *
 * @returns {Promise<User|null>} The first user or null if no users exist
 */
async function findFirstUser() {
  const user = await User.findOne();

  return user;
}

/* E5 - Find User by Primary Key
 * Write a function that finds a user by their ID using findByPk().
 *
 * @param {number} userId - The user ID to search for
 * @returns {Promise<User|null>} The user or null if not found
 */
async function findUserById(userId) {
  const user = await User.findByPk  (userId);

  return user;

}

/* E6 - Find Users by Multiple IDs (whereIn)
 * Write a function that finds all users whose IDs are in a given array.
 * Use the Op.in operator with a where clause.
 *
 * @param {number[]} userIds - Array of user IDs to search for
 * @returns {Promise<User[]>} Array of users with matching IDs
 */
async function findUsersByIds(userIds) {
  const results = await User.findAll({
    where:{
      id:{
        [Op.in] : userIds
      }
    }
  })

  return results;
}

/* E7 - Create a New User
 * Write a function that creates a new user in the database.
 * Use the create() method.
 *
 * @param {string} name - User's name
 * @param {string} email - User's email
 * @param {number} age - User's age (optional)
 * @returns {Promise<User>} The created user
 */
async function createUser(name, email, age = null) {
  const user = await User.create({
    name: name,
    email: email,
    age: age
  });

  return user;
}

/* E8 - Update User by ID
 * Write a function that updates a user's information.
 * Use the update() method with a where clause.
 * Return the number of rows affected.
 *
 * @param {number} userId - The user ID to update
 * @param {Object} updates - Object containing fields to update
 * @returns {Promise<number>} Number of rows updated
 */
async function updateUser(userId, updates) {
  const nr = await User.update(updates,
  {
    where: {
      id: userId
    }
  });

  return nr[0];
}

/* E9 - Find User with Their Posts (Basic Join)
 * Write a function that finds a user by ID and includes all their posts.
 * Use the include option to perform a JOIN.
 *
 * @param {number} userId - The user ID to search for
 * @returns {Promise<User|null>} User with posts included, or null
 */
async function findUserWithPosts(userId) {
  const user = await User.findByPk(userId, {
    include: [{model: Post, as: 'posts'}],
  });

  return user;
}

/* E10 - Find Posts with Keyword in Title or Content
 * Write a function that searches for posts containing a keyword in either title or content.
 * Use Op.or and Op.like operators.
 *
 * @param {string} keyword - The keyword to search for
 * @returns {Promise<Post[]>} Array of posts matching the search
 */
async function searchPosts(keyword) {
  const posts = await Post.findAll({
    where:{
      [Op.or]:[
        {title:{
          [Op.like]: `%${keyword}%`
          }
        },
        {content:{
          [Op.like]: `%${keyword}%`
          }
        }
      ]
    }
  });

  return posts;
}

module.exports = {
  findFirstUser,
  findUserById,
  findUsersByIds,
  createUser,
  updateUser,
  findUserWithPosts,
  searchPosts,
};
